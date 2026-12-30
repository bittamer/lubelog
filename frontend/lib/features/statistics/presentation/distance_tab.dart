import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/badge.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart' show DistanceProblem, MeterChange, Vehicle;
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/period_distance.dart';
import '../domain/stats_providers.dart';
import 'distance_chart.dart';

/// Interactive Distance tab inside Stats: headline usage, adaptive chart, vehicle breakdown and
/// traceable meter/reading history with drill-down to source records.
class DistanceTab extends ConsumerWidget {
  const DistanceTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final result = ref.watch(periodDistanceProvider);
    final incomplete = ref.watch(statsHistoryIncompleteProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    final vehicles = ref.watch(vehicleListProvider).value ?? const <Vehicle>[];
    final vehicleNames = {for (final v in vehicles) v.id: v.name};
    final recordsById = {for (final r in ref.watch(timelineProvider).value ?? const <LocalRecord>[]) r.clientId: r};

    if (result.distanceKm == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (incomplete) ...[
            const SizedBox(height: Space.md),
            Notice(strings.statsIncompleteHistory, tone: NoticeTone.information),
          ],
          const SizedBox(height: 20),
          if (result.hasDiscontinuity)
            EmptyNote(
              icon: SignalIcons.alert,
              heading: strings.statsDiscontinuityOnlyTitle,
              text: strings.statsDiscontinuityOnly,
            )
          else if (result.readings.isNotEmpty)
            EmptyNote(
              icon: SignalIcons.odometer,
              heading: strings.statsNeedMoreReadingsTitle,
              text: strings.statsNeedMoreReadings,
            )
          else
            EmptyNote(icon: SignalIcons.stats, heading: strings.statsEmptyTitle, text: strings.statsEmpty),
          if (result.readings.isNotEmpty)
            _MeterHistorySection(
              readings: result.readings,
              recordsById: recordsById,
              vehicleNames: chosen == null ? vehicleNames : const {},
              formats: formats,
            ),
        ],
      );
    }

    final coveredVehicles = [
      for (final v in result.vehicles)
        if (v.distanceKm != null) v,
    ]..sort((a, b) => b.distanceKm!.compareTo(a.distanceKm!));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.md),
        _HeadlineDistanceCard(result: result, incomplete: incomplete, formats: formats),
        if (incomplete) ...[
          const SizedBox(height: Space.md),
          Notice(strings.statsIncompleteHistory, tone: NoticeTone.information),
        ],
        if (result.buckets.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          DistanceChart(granularity: result.granularity, buckets: result.buckets, formats: formats),
        ],
        if (chosen == null && coveredVehicles.length > 1)
          _VehicleBreakdownSection(vehicles: coveredVehicles, formats: formats),
        if (result.readings.isNotEmpty)
          _MeterHistorySection(
            readings: result.readings,
            recordsById: recordsById,
            vehicleNames: chosen == null ? vehicleNames : const {},
            formats: formats,
          ),
      ],
    );
  }
}

class _HeadlineDistanceCard extends StatelessWidget {
  const _HeadlineDistanceCard({required this.result, required this.incomplete, required this.formats});

  final PeriodDistance result;
  final bool incomplete;
  final Formats formats;

  String? _coverageText(Strings strings) {
    final start = result.coveredStart;
    final end = result.coveredEnd;
    if (start == null || end == null) return null;
    final startText = formats.date(start.iso);
    if (start == end) return strings.statsCoveredSingle(startText);
    return strings.statsCoveredRange(startText, formats.date(end.iso));
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formatted = formats.travelled(result.distanceKm!);
    final headline = result.minimum ? strings.atLeast(formatted) : formatted;
    final coverage = _coverageText(strings);
    final compact = MediaQuery.sizeOf(context).width < 340;

    return Well(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings.statsDistanceCovered,
              style: sans(13, weight: FontWeight.w500, color: signal.muted),
            ),
            const SizedBox(height: 4),
            Text(
              headline,
              key: const ValueKey('stats-distance-headline'),
              style: reading(compact ? 36 : 44, height: 1.05, color: signal.ink),
            ),
            if (coverage != null) ...[const SizedBox(height: 6), Text(coverage, style: sans(13, color: signal.muted))],
            if (result.estimated || result.minimum || incomplete) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (result.estimated) StatusTag(strings.statsEstimatedBoundary, icon: SignalIcons.clock),
                  if (result.minimum) StatusTag(strings.statsMinimumGap, icon: SignalIcons.alert, warning: true),
                  if (incomplete) StatusTag(strings.statsPartialHistory, icon: SignalIcons.offline, warning: true),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VehicleBreakdownSection extends StatelessWidget {
  const _VehicleBreakdownSection({required this.vehicles, required this.formats});

  final List<VehiclePeriodDistance> vehicles;
  final Formats formats;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final maxKm = vehicles.fold<double>(
      0,
      (best, v) => v.distanceKm != null && v.distanceKm!.toDouble() > best ? v.distanceKm!.toDouble() : best,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(strings.statsByVehicle),
        const SizedBox(height: Space.sm),
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.panel,
            borderRadius: Radii.panel,
            border: Border.all(color: signal.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, item) in vehicles.indexed)
                  _VehicleRow(
                    item: item,
                    fraction: maxKm > 0 && item.distanceKm != null
                        ? (item.distanceKm!.toDouble() / maxKm).clamp(0.0, 1.0)
                        : 0.0,
                    formats: formats,
                    divider: index > 0,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _VehicleRow extends StatelessWidget {
  const _VehicleRow({required this.item, required this.fraction, required this.formats, required this.divider});

  final VehiclePeriodDistance item;
  final double fraction;
  final Formats formats;
  final bool divider;

  String? _range(Strings strings) {
    final s = item.coveredStart;
    final e = item.coveredEnd;
    if (s == null || e == null) return null;
    if (s == e) return formats.date(s.iso);
    return '${formats.date(s.iso)} – ${formats.date(e.iso)}';
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formatted = formats.travelled(item.distanceKm ?? Decimal.zero);
    final valueText = item.minimum ? strings.atLeast(formatted) : formatted;
    final range = _range(strings);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: divider ? Border(top: BorderSide(color: signal.line)) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 4,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text(
                      item.name,
                      style: sans(15, weight: FontWeight.w600, color: signal.ink),
                    ),
                    if (item.archived) SignalBadge(strings.archived),
                  ],
                ),
                Text(valueText, style: reading(20, height: 1.15, color: signal.ink)),
              ],
            ),
            if (range != null) ...[const SizedBox(height: 2), Text(range, style: sans(13, color: signal.muted))],
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(99)),
              child: ColoredBox(
                color: signal.well,
                child: SizedBox(
                  height: 5,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: fraction > 0 ? fraction.clamp(0.04, 1.0) : 0.0,
                      child: ColoredBox(color: signal.accent, child: const SizedBox.expand()),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeterHistorySection extends StatelessWidget {
  const _MeterHistorySection({
    required this.readings,
    required this.recordsById,
    required this.vehicleNames,
    required this.formats,
  });

  final List<PeriodReading> readings;
  final Map<String, LocalRecord> recordsById;
  final Map<String, String> vehicleNames;
  final Formats formats;

  static String? _change(Observation reading, Strings strings, Formats formats) =>
      switch ((reading.change, reading.endKm)) {
        (MeterChange.none, _) => null,
        (MeterChange.rollover, final end?) => strings.rolledOverAt(formats.travelled(end)),
        (MeterChange.replacement, final end?) => strings.replacedAt(formats.travelled(end)),
        (MeterChange.replacement, null) => strings.replaced,
        _ => null,
      };

  static String? _problem(Measured row, Strings strings) => switch (row.problem) {
    DistanceProblem.none => null,
    DistanceProblem.outOfLine => strings.problemOutOfLine,
    DistanceProblem.unexplainedDrop =>
      row.reading.change == MeterChange.none ? strings.problemDrop : strings.problemChange,
    DistanceProblem.endUnknown => strings.problemEnd,
  };

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(strings.statsMeterHistory),
        const SizedBox(height: Space.sm),
        for (final item in readings)
          _ReadingDrillRow(
            item: item,
            record: recordsById[item.measured.reading.id],
            vehicleName: vehicleNames[item.vehicleId],
            formats: formats,
            changeText: _change(item.measured.reading, strings, formats),
            problemText: _problem(item.measured, strings),
            signal: signal,
          ),
      ],
    );
  }
}

class _ReadingDrillRow extends StatelessWidget {
  const _ReadingDrillRow({
    required this.item,
    required this.record,
    required this.vehicleName,
    required this.formats,
    required this.changeText,
    required this.problemText,
    required this.signal,
  });

  final PeriodReading item;
  final LocalRecord? record;
  final String? vehicleName;
  final Formats formats;
  final String? changeText;
  final String? problemText;
  final Signal signal;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final measured = item.measured;
    final odometer = record?.odometer(formats);
    final odometerLabel = odometer != null ? formats.odometerText(odometer) : formats.travelled(measured.reading.km);
    final cumulative = measured.restarted ? measured.distance : null;

    return MergeSemantics(
      child: TextButton(
        key: ValueKey('stats-reading-${measured.reading.id}'),
        onPressed: () => openRecord(context, measured.reading.id),
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(double.infinity, touchTarget)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 9)),
          overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
          shape: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? RoundedRectangleBorder(
                    borderRadius: Radii.control,
                    side: BorderSide(color: signal.ink, width: 2),
                  )
                : LinearBorder.top(side: BorderSide(color: signal.line)),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Center(child: SignalIcon(SignalIcons.odometer, size: 22, color: signal.action)),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(odometerLabel, style: reading(22, height: 1.15, color: signal.ink)),
                      if (measured.trip case final trip?)
                        Text('+${formats.travelled(trip)}', style: sans(14, color: signal.muted)),
                      if (item.boundary) SignalBadge(strings.statsBoundaryReading),
                    ],
                  ),
                  Text(
                    [?vehicleName, formats.moment(measured.reading.at)].join(' · '),
                    style: sans(13, color: signal.muted),
                  ),
                  if (changeText case final change?) Text(change, style: sans(14, color: signal.ink)),
                  if (cumulative != null)
                    Text(
                      measured.minimum
                          ? strings.distanceThenAtLeast(formats.travelled(cumulative))
                          : strings.distanceThen(formats.travelled(cumulative)),
                      style: sans(14, color: signal.ink),
                    ),
                  if (problemText case final problem?)
                    Padding(padding: const EdgeInsets.only(top: 3), child: Caution(problem)),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            SignalIcon(SignalIcons.right, size: 18, color: signal.muted),
          ],
        ),
      ),
    );
  }
}
