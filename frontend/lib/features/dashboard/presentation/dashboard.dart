import 'dart:math' as math;

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle, StatsPeriod;
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../capture/domain/charging.dart';
import '../../capture/domain/expense.dart';
import '../../capture/presentation/add_sheet.dart';
import '../../history/domain/timeline.dart';
import '../../history/presentation/fuel_summary.dart';
import '../../statistics/domain/charging_provider.dart';
import '../../statistics/domain/fuel_provider.dart';
import '../../statistics/domain/spend.dart';
import '../../statistics/domain/spend_providers.dart';
import '../../statistics/domain/stats_period.dart';
import '../../statistics/domain/stats_providers.dart';
import '../../statistics/presentation/spend_tab.dart';
import '../../vehicles/presentation/vehicle_art.dart';

const homePeriod = PeriodSelection.preset(StatsPeriod.thisMonth);

void inspectMonth(BuildContext context, WidgetRef ref, StatsTab tab) {
  ref.read(statsPeriodProvider.notifier).inspect(homePeriod);
  ref.read(statsTabProvider.notifier).choose(tab);
  context.go(Routes.stats);
}

/// Only the calendar has a known maximum. Leave the distance rim ungraduated.
class DashboardDial extends StatelessWidget {
  const DashboardDial({super.key, required this.child, this.calendar});
  final CalendarDate? calendar;
  final Widget child;
  @override
  Widget build(BuildContext context) => Center(
    child: FractionallySizedBox(
      widthFactor: .9,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: AspectRatio(
          aspectRatio: 340 / 246,
          child: CustomPaint(painter: _Rim(Signal.of(context), calendar), child: child),
        ),
      ),
    ),
  );
}

class _Rim extends CustomPainter {
  const _Rim(this.signal, this.calendar);
  final CalendarDate? calendar;
  final Signal signal;
  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width * .46;
    canvas.translate(size.width / 2, size.height * .75);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = signal.edge
      ..strokeWidth = 6;
    canvas.drawArc(Rect.fromCircle(center: Offset.zero, radius: radius), -math.pi, math.pi, false, paint);
    if (calendar case final today?) {
      final days = CalendarDate.daysInMonth(today.year, today.month);
      paint.color = signal.accent;
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radius),
        -math.pi,
        math.pi * today.day / days,
        false,
        paint,
      );
      paint.strokeWidth = 2;
      for (var day = 0; day <= days; day++) {
        paint.color = day <= today.day ? signal.accent : signal.tick;
        canvas.drawLine(Offset(-radius + 6, 0), Offset(-radius + (day % 5 == 0 ? 15 : 10), 0), paint);
        canvas.rotate(math.pi / days);
      }
      return;
    }
    paint.strokeWidth = 2;
    for (var i = 0; i <= 48; i++) {
      final major = i % 6 == 0;
      paint.color = major ? signal.accent : signal.tick;
      canvas.drawLine(Offset(-radius + 6, 0), Offset(-radius + (major ? 16 : 10), 0), paint);
      canvas.rotate(math.pi / 48);
    }
  }

  @override
  bool shouldRepaint(_Rim oldDelegate) => signal != oldDelegate.signal || calendar != oldDelegate.calendar;
}

class DistanceFace extends ConsumerWidget {
  const DistanceFace(this.vehicle, {super.key});
  final Vehicle vehicle;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context);
    final f = ref.watch(formatsProvider);
    final d = ref.watch(distanceForProvider(homePeriod));
    final value = f.travelled(d.distanceKm!);
    return DashboardDial(
      child: TextButton(
        onPressed: () => inspectMonth(context, ref, StatsTab.distance),
        child: FractionallySizedBox(
          widthFactor: .64,
          heightFactor: .8,
          alignment: Alignment.bottomCenter,
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: Radii.control,
                  child: VehiclePicture(vehicle, large: true, silhouetteWidth: 170),
                ),
              ),
              FittedBox(
                child: Text(d.minimum ? s.atLeast(value) : value, style: reading(34, color: signal.ink)),
              ),
              FittedBox(
                child: Text('${s.distance} · ${s.statsPeriodThisMonth}', style: sans(14, color: signal.muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MonthSummary extends ConsumerWidget {
  const MonthSummary(this.records, {super.key, this.distance = false});

  /// Whether to show the distance here, because a schedule has taken its place on the dial.
  final bool distance;
  final List<LocalRecord> records;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context);
    final f = ref.watch(formatsProvider);
    final data = ref.watch(spendForProvider(homePeriod));
    final report = data.report, span = report.span!;
    final d = ref.watch(distanceForProvider(homePeriod));
    final fuel = ref.watch(fuelForProvider(homePeriod)).values.firstOrNull;
    final charge = ref.watch(chargingForProvider(homePeriod)).firstOrNull;
    final hidden = ref.watch(hiddenMetricsProvider);
    final rate = report.costs.rates(f, data.currency, data.km, covered: data.km != null).last;
    final total = report.costs.total;
    final note = sans(13, color: signal.muted);
    final start = d.coveredStart, end = d.coveredEnd;
    Widget metric(String title, String value, StatsTab tab, {String? detail}) =>
        DashboardMetric(title: title, value: value, detail: detail, onPressed: () => inspectMonth(context, ref, tab));
    final categories = [s.costCategories, ...report.categories.keys.map((c) => spendCategoryLabel(c, s))].join(' · ');
    final metrics = [
      if (d.distanceKm case final km? when distance)
        metric(s.distance, d.minimum ? s.atLeast(f.travelled(km)) : f.travelled(km), StatsTab.distance),
      if (total != null && !hidden.contains(HomeMetric.spending))
        metric(s.recordedSpending, f.money(total, data.currency), StatsTab.costs, detail: categories),
      if (rate != null && !hidden.contains(HomeMetric.rate))
        metric(
          s.recordedRate(f.distanceUnit),
          rate,
          StatsTab.costs,
          detail: hidden.contains(HomeMetric.spending) ? categories : null,
        ),
      if (!hidden.contains(HomeMetric.efficiency)) ...[
        if (fuel != null && fuel.intervals.isNotEmpty)
          metric(
            s.fuelEfficiency,
            f.fuelEfficiency(fuel.distanceKm!, fuel.litres!)!,
            StatsTab.energy,
            detail: s.statsFuelPeriod,
          ),
        if (charge != null && charge.usage.kmPerKwh != null)
          metric(
            s.chargingEfficiency,
            f.chargingEfficiency(charge.distance.distanceKm!, charge.usage.kwh!)!,
            StatsTab.energy,
          ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.sm,
      children: [
        if (data.partial) Text(s.statsPartialHistory, style: note),
        if (records.any((r) => r.syncStatus == SyncStatus.pending)) Text(s.homePending, style: note),
        if (report.otherCurrency) Text(s.costCurrency, style: note),
        if (metrics.isNotEmpty || d.distanceKm != null)
          Text('${f.date(span.start.iso)} – ${f.date(span.end.iso)}', style: sans(15, weight: FontWeight.w600)),
        if (start != null &&
            end != null &&
            d.distanceKm != null &&
            (start != span.start || end != span.end || d.estimated))
          Text(
            [
              if (start != span.start || end != span.end) s.statsCoveredRange(f.date(start.iso), f.date(end.iso)),
              if (d.estimated) s.statsEstimatedBoundary,
            ].join(' · '),
            style: note,
          ),
        if (d.distanceKm == null && records.any((r) => r.odometerKm != null))
          Text(d.hasDiscontinuity ? s.statsDiscontinuityOnly : s.homeReading, style: note),
        if (metrics.isNotEmpty)
          LayoutBuilder(
            builder: (context, box) {
              final columns = metrics.length > 1 && box.maxWidth >= MediaQuery.textScalerOf(context).scale(320);
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final child in metrics)
                    SizedBox(width: columns ? (box.maxWidth - 8) / 2 : box.maxWidth, child: child),
                ],
              );
            },
          ),
        if (total != null && rate == null && !hidden.contains(HomeMetric.rate) && d.distanceKm != null)
          Text(s.costCoverage, style: note),
        if (!hidden.contains(HomeMetric.trend))
          SpendingTrend(
            report: SpendReport(
              records,
              data.vehicles,
              data.currency,
              PeriodSelection.defaultSelection.resolve(span.end),
            ),
            currency: data.currency,
          ),
      ],
    );
  }
}

class DashboardMetric extends StatelessWidget {
  const DashboardMetric({super.key, required this.title, required this.value, required this.onPressed, this.detail});
  final String title, value;
  final String? detail;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: signal.panel,
        padding: const EdgeInsets.all(12),
        shape: const RoundedRectangleBorder(borderRadius: Radii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: sans(14, color: signal.ink)),
              ),
              SignalIcon(SignalIcons.right, size: 16, color: signal.action),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: reading(28, color: signal.ink)),
            ),
          ),
          if (detail != null) Text(detail!, style: sans(13, color: signal.muted)),
        ],
      ),
    );
  }
}

class SpendingTrend extends ConsumerWidget {
  const SpendingTrend({super.key, required this.report, required this.currency, this.names = const {}});
  final Map<String, String> names;
  final SpendReport report;
  final String currency;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = report.periods;
    if (groups.length < 2) return const SizedBox.shrink();
    final f = ref.watch(formatsProvider);
    final peak = groups.values.map((g) => g.amount.toDouble()).reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(Strings.of(context).monthlySpend),
        for (final entry in groups.entries)
          SpendBreakdown(
            key: ValueKey(entry.key),
            title: f.month(entry.key.start.asLocal),
            group: entry.value,
            amount: f.money(entry.value.amount, currency),
            fraction: peak == 0 ? 0 : entry.value.amount.toDouble() / peak,
            vehicleName: (id) => names[id],
          ),
      ],
    );
  }
}

class RecentActivity extends ConsumerWidget {
  const RecentActivity(this.records, {super.key, this.names = const {}});
  final Iterable<LocalRecord> records;
  final Map<String, String> names;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context);
    final f = ref.watch(formatsProvider);
    Widget row(LocalRecord r) {
      final kind = RecordKind.values.asNameMap()[r.recordType] ?? RecordKind.odometer;
      final title = switch (kind) {
        RecordKind.maintenance => r.description,
        RecordKind.expense => r.expense?.title(s) ?? s.expense,
        RecordKind.note => r.notes.split('\n').first,
        RecordKind.odometer => s.odometerReading,
        _ => kind.describe(s).$1,
      };
      final amount = r.totalAmount;
      final odo = r.odometer(f);
      return ActionRow(
        key: ValueKey(r.clientId),
        leading: kind.icon,
        title: [
          if (title.isNotEmpty) title else kind.describe(s).$1,
          if (amount != null)
            f.money(Decimal.parse(amount), r.currency)
          else if (r.fuel case final fuel?)
            fuelSummary(r, fuel, s, f)
          else if (r.chargingJson != null)
            r.sessionSummary(s, f)
          else if (odo != null)
            f.odometerText(odo),
        ].join(' · '),
        subtitle: [
          ?names[r.vehicleId],
          f.moment(r.occurredAt),
          if (r.syncStatus == SyncStatus.pending) s.pending,
          if (r.syncStatus == SyncStatus.failed) s.notAccepted,
        ].join(' · '),
        trailing: SignalIcons.right,
        onPressed: () => openRecord(context, r.clientId),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [SectionTitle(s.recentActivity), for (final r in records.take(3)) row(r)],
    );
  }
}

class MetricSettings extends ConsumerStatefulWidget {
  const MetricSettings({super.key});
  @override
  ConsumerState<MetricSettings> createState() => _MetricSettingsState();
}

class _MetricSettingsState extends ConsumerState<MetricSettings> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final hidden = ref.watch(hiddenMetricsProvider);
    return Column(
      children: [
        ActionRow(
          title: s.homeMetrics,
          leading: SignalIcons.settings,
          trailing: open ? SignalIcons.up : SignalIcons.down,
          onPressed: () => setState(() => open = !open),
        ),
        if (open)
          for (final m in HomeMetric.values)
            TickRow(
              label: switch (m) {
                HomeMetric.spending => s.recordedSpending,
                HomeMetric.rate => s.recordedRate(ref.watch(formatsProvider).distanceUnit),
                HomeMetric.efficiency => s.statsTabEnergy,
                HomeMetric.trend => s.monthlySpend,
              },
              hint: null,
              value: !hidden.contains(m),
              onChanged: (v) => ref.read(hiddenMetricsProvider.notifier).show(m, v),
            ),
      ],
    );
  }
}

class CalendarFace extends StatelessWidget {
  const CalendarFace({super.key, required this.today, required this.amount, required this.onPressed});
  final CalendarDate today;
  final String? amount;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context);
    final days = CalendarDate.daysInMonth(today.year, today.month);
    return DashboardDial(
      calendar: today,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        child: FractionallySizedBox(
          widthFactor: .72,
          heightFactor: .76,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.recordedSpending, style: sans(15, color: signal.ink)),
                  Text(amount ?? '—', style: reading(38, color: signal.ink)),
                  Text('${s.calendarProgress} · ${today.day}/$days', style: sans(14, color: signal.muted)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
