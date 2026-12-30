import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/preferences.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../capture/domain/maintenance.dart';
import '../../history/presentation/record_row.dart';
import '../domain/maintenance_stats.dart';
import '../domain/stats_period.dart';
import '../domain/stats_providers.dart';

class MaintenanceTab extends ConsumerStatefulWidget {
  const MaintenanceTab({super.key});
  @override
  ConsumerState<MaintenanceTab> createState() => _MaintenanceTabState();
}

class _MaintenanceTabState extends ConsumerState<MaintenanceTab> {
  bool spending = false;
  DateSpan? selected;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final task = ref.watch(maintenanceTaskProvider);
    final f = ref.watch(formatsProvider);
    final signal = Signal.of(context);
    final incomplete = ref.watch(statsHistoryIncompleteProvider);
    final stats = ref.watch(maintenanceStatsProvider(task));
    final names = {for (final v in stats.vehicles) v.vehicle.id: v.vehicle.name};
    final keys = stats.tasks.keys.toList()..sort();
    final heading = sans(17, weight: FontWeight.w600, color: signal.ink);
    final small = sans(13, color: signal.muted);
    final bucket = stats.buckets.where((b) => b.span == selected).firstOrNull;
    final visits = stats.history.reversed.where((v) {
      final day = CalendarDate.fromDateTime(v.record.occurredAt.toLocal());
      return bucket == null || day >= bucket.span.start && day <= bucket.span.end;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.md),
        if (incomplete) Notice(s.statsIncompleteHistory, tone: NoticeTone.information),
        if (keys.isNotEmpty || task.isNotEmpty) ...[
          Text(s.visitTask, style: small),
          DropdownButton<String>(
            isExpanded: true,
            itemHeight: null,
            value: task,
            dropdownColor: signal.panel,
            style: sans(16, color: signal.ink),
            items: [
              DropdownMenuItem(value: '', child: Text(s.maintenanceAll)),
              if (task.isNotEmpty && !keys.contains(task)) DropdownMenuItem(value: task, child: Text(task)),
              for (final key in keys)
                DropdownMenuItem(
                  value: key,
                  child: Text(stats.tasks[key]!, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              ref.read(maintenanceTaskProvider.notifier).choose(value ?? '');
              setState(() => selected = null);
            },
          ),
          const SizedBox(height: Space.sm),
        ],
        if (stats.history.isEmpty)
          EmptyNote(icon: SignalIcons.care, heading: s.maintenanceEmpty, text: s.maintenanceNoVisits)
        else ...[
          Well(
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(s.maintenanceInvoices, style: small),
                  Text(_amount(stats.totals, f, s), style: reading(30, color: signal.ink)),
                  Text(_count(stats.totals, s), style: sans(15, color: signal.ink)),
                  if (task.isNotEmpty) Text(s.maintenanceWhole, style: small),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          SegmentedChoice<bool>(
            label: s.maintenanceTrend,
            options: {false: s.maintenanceFrequency, true: s.spending},
            selected: spending,
            onSelected: (value) => setState(() => spending = value),
          ),
          _Trend(
            stats.buckets,
            spending: spending,
            formats: f,
            selected: bucket?.span,
            onSelect: (span) => setState(() => selected = span == selected ? null : span),
          ),
          if (bucket != null)
            TextButton(
              onPressed: () => setState(() => selected = null),
              child: Text(
                '${_range(bucket.span, f)} · ${_count(bucket.totals, s)} · ${_amount(bucket.totals, f, s)} ×',
              ),
            ),
          const SizedBox(height: Space.md),
          for (final summary in stats.vehicles) ...[
            Text(summary.vehicle.name, style: heading),
            if (names.length > 1) Text('${_count(summary.totals, s)} · ${_amount(summary.totals, f, s)}'),
            Text(s.maintenanceSince(f.date(summary.last.iso)), style: small),
            if (!incomplete) ...[
              Text(s.maintenanceThrough(f.date(summary.asOf.iso), s.maintenanceElapsed(summary.days))),
              if (summary.km case final km?) Text(s.maintenanceThrough(f.date(summary.through!.iso), f.travelled(km))),
            ],
            const SizedBox(height: Space.md),
          ],
          Text(s.maintenanceHistory, style: heading),
          if (bucket != null) Text(_range(bucket.span, f), style: small),
          for (final visit in visits) ...[
            RecordRow(
              visit.record,
              key: ValueKey('maintenance-visit-${visit.record.clientId}'),
              vehicleName: names.length > 1 ? names[visit.record.vehicleId] : null,
            ),
            if (!incomplete && visit.days != null)
              Text(
                s.maintenancePrevious(
                  [s.maintenanceElapsed(visit.days!), if (visit.km case final km?) f.travelled(km)].join(' · '),
                ),
                style: small,
              ),
          ],
        ],
      ],
    );
  }
}

String _range(DateSpan span, Formats f) =>
    span.days == 1 ? f.date(span.start.iso) : '${f.date(span.start.iso)} – ${f.date(span.end.iso)}';
String _amount(InvoiceTotals totals, Formats f, Strings s) =>
    totals.total == null ? s.visitUnknown : visitMoney(totals.total!, totals.currency, f);
String _count(InvoiceTotals totals, Strings s) =>
    [s.maintenanceVisits(totals.count), if (totals.unknown > 0) s.maintenanceUnknown(totals.unknown)].join(' · ');

class _Trend extends StatelessWidget {
  const _Trend(
    this.buckets, {
    required this.spending,
    required this.formats,
    required this.selected,
    required this.onSelect,
  });
  final List<ServiceBucket> buckets;
  final bool spending;
  final Formats formats;
  final DateSpan? selected;
  final ValueChanged<DateSpan> onSelect;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final s = Strings.of(context);
    double height(ServiceBucket b) => spending ? (b.totals.total?.toDouble() ?? 0) : b.totals.count.toDouble();
    final peak = buckets.map(height).reduce(math.max);
    String label(ServiceBucket b) {
      if (!spending) return '${b.totals.count}';
      if (b.totals.count == 0) return '–';
      return _amount(b.totals, formats, s);
    }

    final days = buckets.first.span.start.daysUntil(buckets.last.span.end) + 1;
    final date = days > 731
        ? DateFormat.y(formats.language)
        : days > 120
        ? DateFormat.MMM(formats.language)
        : DateFormat.MMMd(formats.language);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final b in buckets)
            Semantics(
              selected: selected == b.span,
              label: [
                _range(b.span, formats),
                _count(b.totals, s),
                if (b.totals.count > 0) _amount(b.totals, formats, s),
              ].join(', '),
              child: TextButton(
                key: ValueKey('maintenance-bucket-${b.span.start.iso}'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  minimumSize: const Size(48, 48),
                  backgroundColor: selected == b.span ? signal.well : null,
                ),
                onPressed: b.totals.count == 0 ? null : () => onSelect(b.span),
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label(b), style: reading(14, color: signal.ink)),
                      Container(
                        width: 20,
                        height: peak == 0 ? 2 : 2 + 60 * height(b) / peak,
                        decoration: BoxDecoration(
                          color: height(b) == 0 ? signal.line : signal.action,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(date.format(b.span.start.asLocal), style: sans(12, color: signal.muted)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
