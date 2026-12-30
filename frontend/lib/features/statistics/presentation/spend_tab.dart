import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show AnalyticsGranularity;
import '../../../core/l10n/generated/strings.dart';
import '../../capture/domain/expense.dart';
import '../../history/domain/timeline.dart';
import '../../history/presentation/record_row.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../domain/spend.dart';
import '../domain/spend_providers.dart';
import '../domain/stats_period.dart';

String spendCategoryLabel(SpendCategory c, Strings s) =>
    c.expense?.nameIn(s) ??
    switch (c.kind) {
      'fuel' => s.fuel,
      'charging' => s.charging,
      'maintenance' => s.maintenance,
      _ => s.expense,
    };

class SpendTab extends ConsumerWidget {
  const SpendTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context);
    final f = ref.watch(formatsProvider);
    final data = ref.watch(spendProvider);
    final report = data.report;
    final synced = ref.watch(lastSyncedProvider).value;
    final all = ref.watch(chosenVehicleProvider) == null;
    final signal = Signal.of(context);
    final small = sans(13, color: signal.muted);
    final costs = report.costs;
    final rates = costs.rates(f, data.currency, data.km, covered: data.km != null);
    final labels = [s.costEnergy, s.costRunning, s.costTotal];
    final total = costs.total;
    String money(Decimal amount) => f.money(amount, data.currency);
    String period(DateSpan span) => switch (chooseGranularity(report.span!)) {
      AnalyticsGranularity.monthly => f.month(span.start.asLocal),
      AnalyticsGranularity.yearly => span.start.year.toString(),
      _ when span.start == span.end => f.date(span.start.iso),
      _ => '${f.date(span.start.iso)} – ${f.date(span.end.iso)}',
    };
    Widget group(Object id, String title, SpendGroup group) => SpendBreakdown(
      key: ValueKey(id),
      title: title,
      group: group,
      amount: money(group.amount),
      fraction: total == Decimal.zero ? 0 : group.amount.toDouble() / total!.toDouble(),
      vehicleName: (id) => all ? data.vehicles[id]?.name : null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.md),
        if (data.partial) ...[
          Notice(
            [
              s.statsPartialHistory,
              s.statsIncompleteHistory,
              if (data.missing.isNotEmpty) '${s.costArchived} · ${data.missing.join(', ')}',
            ].join('\n'),
            tone: NoticeTone.information,
          ),
          const SizedBox(height: Space.md),
        ],
        if (report.otherCurrency) Notice(s.costCurrency, tone: NoticeTone.information),
        Well(
          child: Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Text(s.recordedSpending, style: sans(14, color: signal.muted)),
                if (total != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        money(total),
                        key: const ValueKey('spend-total'),
                        style: reading(40, color: signal.ink),
                      ),
                    ),
                  )
                else if (!data.partial)
                  Text(s.costEmpty),
                if (report.span case final span?)
                  Text('${f.date(span.start.iso)} – ${f.date(span.end.iso)}', style: small),
                if (synced != null) Text('${s.syncLast} · ${f.moment(synced)}', style: small),
                if (report.pending) Text(s.costPending, style: small),
                if (total != null) ...[
                  const SizedBox(height: 4),
                  for (final (i, value) in costs.values.indexed)
                    if (value != null && (i != 2 || rates[i] != null))
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        children: [
                          Text(
                            labels[i],
                            style: sans(15, weight: FontWeight.w600, color: signal.ink),
                          ),
                          if (i != 2) Text(money(value), style: reading(19, color: signal.ink)),
                          if (rates[i] != null) Text(rates[i]!, style: reading(19, color: signal.action)),
                        ],
                      ),
                  if (rates.last == null)
                    Text(s.costCoverage, style: small)
                  else
                    Text(
                      [f.travelled(data.km!), if (data.estimated) s.statsEstimatedBoundary].join(' · '),
                      style: small,
                    ),
                  Text(s.costIncludes, style: small),
                ],
              ],
            ),
          ),
        ),
        if (total != null) ...[
          if (all) ...[
            SectionTitle(s.statsByVehicle),
            for (final entry in report.vehicles.entries)
              group(
                entry.key,
                [
                  data.vehicles[entry.key]!.name,
                  if (data.vehicles[entry.key]!.archivedAt != null) s.archived,
                ].join(' · '),
                entry.value,
              ),
          ],
          SectionTitle(s.costCategories),
          for (final entry in report.categories.entries)
            group(entry.key, spendCategoryLabel(entry.key, s), entry.value),
          SectionTitle(s.costTrend),
          for (final entry in report.periods.entries) group(entry.key, period(entry.key), entry.value),
        ],
      ],
    );
  }
}

class SpendBreakdown extends StatefulWidget {
  const SpendBreakdown({
    super.key,
    required this.title,
    required this.amount,
    required this.group,
    required this.fraction,
    required this.vehicleName,
  });
  final String title, amount;
  final SpendGroup group;
  final double fraction;
  final String? Function(String) vehicleName;

  @override
  State<SpendBreakdown> createState() => _SpendBreakdownState();
}

class _SpendBreakdownState extends State<SpendBreakdown> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          child: TextButton(
            onPressed: () => setState(() => open = !open),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 10,
                        children: [
                          Text(widget.title, style: sans(15, color: signal.ink)),
                          Text(widget.amount, style: reading(20, color: signal.ink)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    SignalIcon(open ? SignalIcons.up : SignalIcons.down, color: signal.muted, size: 18),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: ColoredBox(
                    color: signal.well,
                    child: FractionallySizedBox(
                      widthFactor: widget.fraction,
                      alignment: Alignment.centerLeft,
                      child: Container(height: 5, color: signal.accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (open)
          for (final record in widget.group.records)
            RecordRow(record, key: ValueKey(record.clientId), vehicleName: widget.vehicleName(record.vehicleId)),
      ],
    );
  }
}
