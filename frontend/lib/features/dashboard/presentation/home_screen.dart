import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/drums.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle;
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../care/domain/cue.dart';
import '../../care/domain/reminders.dart';
import '../../care/presentation/care_cue.dart';
import '../../garage/presentation/personal_garage_panel.dart';
import '../../history/domain/timeline.dart';
import '../../history/presentation/record_row.dart';
import '../../statistics/domain/spend.dart';
import '../../statistics/domain/spend_providers.dart';
import '../../statistics/domain/stats_period.dart';
import '../../statistics/domain/stats_providers.dart';
import '../../statistics/presentation/spend_tab.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicle_sheet.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import 'dashboard.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(vehicleListProvider);
    final active = ref.watch(vehiclesProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    if (chosen != null) return _VehicleDashboard(chosen, key: ValueKey(chosen.id));
    if (active.isNotEmpty) return _AllVehicles(active);
    return PageBody(
      inset: Space.sm,
      children: [
        const SizedBox(height: 2),
        // Never claim there is nothing before the server has said so.
        if (list.hasValue || list.isLoading)
          _FirstVehicle(loading: !list.hasValue, archived: ref.watch(archivedVehiclesProvider).isNotEmpty)
        else
          const VehiclesNotReady(),
        if (list.hasValue || list.isLoading) const _Garage(),
      ],
    );
  }
}

class _Garage extends ConsumerWidget {
  const _Garage();

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(accountIdProvider)) {
    final account? => Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: PersonalGaragePanel(accountId: account),
    ),
    null => const SizedBox.shrink(),
  };
}

class _FirstVehicle extends StatelessWidget {
  const _FirstVehicle({required this.loading, required this.archived});
  final bool loading, archived;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    return Well(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 34, 20, 30),
        child: Column(
          children: [
            const Drums(),
            const SizedBox(height: 22),
            Semantics(
              header: true,
              child: Text(
                loading
                    ? strings.openingVehicles
                    : archived
                    ? strings.noActiveVehicles
                    : strings.noVehicles,
                textAlign: TextAlign.center,
                style: sans(20, weight: FontWeight.w600, height: 1.25, color: signal.ink),
              ),
            ),
            if (!loading)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    Text(
                      archived ? strings.noActiveVehiclesHelp : strings.homeEmpty,
                      textAlign: TextAlign.center,
                      style: sans(15, color: signal.muted),
                    ),
                    const SizedBox(height: 20),
                    ActionButton(
                      label: strings.addVehicle,
                      onPressed: () => openForm(context, Routes.newVehicle, Routes.home),
                    ),
                    if (archived) ...[
                      const SizedBox(height: 10),
                      ActionButton(
                        label: strings.manageVehicles,
                        style: ActionStyle.outlined,
                        onPressed: () => context.go(Routes.vehicles),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Says so when nobody knows what is due, since Home would otherwise look as if nothing was.
class _CareMissing extends ConsumerWidget {
  const _CareMissing();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminders = ref.watch(reminderListProvider);
    if (reminders.hasValue || !reminders.hasError) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Text(Strings.of(context).careNotHere, style: sans(13, color: Signal.of(context).muted)),
    );
  }
}

class _AllVehicles extends ConsumerWidget {
  const _AllVehicles(this.vehicles);
  final List<Vehicle> vehicles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context);
    final f = ref.watch(formatsProvider);
    final (:spend, :distance) = ref.watch(overviewProvider(homePeriod));
    final records = ref.watch(timelineProvider).value ?? const <LocalRecord>[];
    final synced = ref.watch(lastSyncedProvider).value;
    final report = spend.report, currency = spend.currency;
    final span = report.span!, total = report.costs.total;
    final today = span.end;
    final previous = previousElapsedMonth(today);
    final prior = SpendReport(records, spend.vehicles, currency, previous);
    final trend = SpendReport(records, spend.vehicles, currency, PeriodSelection.defaultSelection.resolve(today));
    final before = prior.costs.total;
    final delta = !spend.partial && total != null && before != null && !report.otherCurrency && !prior.otherCurrency
        ? total - before
        : null;
    final rate = report.costs.rates(f, currency, spend.km, covered: spend.km != null).last;
    final names = {for (final v in spend.vehicles.values) v.id: v.name};
    final note = sans(13, color: signal.muted);
    String dates(DateSpan period) => '${f.date(period.start.iso)} – ${f.date(period.end.iso)}';
    void inspect(StatsTab tab) {
      ref.read(statsActiveOnlyProvider.notifier).set(false);
      inspectMonth(context, ref, tab);
    }

    Widget comparison(Vehicle vehicle) {
      final amount = report.vehicles[vehicle.id]?.amount;
      final usage = distance.vehicles.firstWhere((v) => v.vehicleId == vehicle.id);
      final km = usage.distanceKm;
      final details = [
        if (vehicle.archivedAt != null) s.archived,
        if (amount != null) f.money(amount, currency),
        if (km != null) usage.minimum ? s.atLeast(f.travelled(km)) : f.travelled(km),
        if (km != null && !usage.coversWindow) s.statsChargingPartial,
      ];
      return ActionRow(
        picture: VehicleThumbnail(vehicle),
        title: vehicle.name,
        subtitle: details.isEmpty ? VehicleRow.describe(vehicle, s) : details.join(' · '),
        trailing: SignalIcons.right,
        onPressed: vehicle.archivedAt == null
            ? () => ref.read(vehicleChoiceProvider.notifier).choose(vehicle.id)
            : () => inspect(amount != null ? StatsTab.costs : StatsTab.distance),
      );
    }

    return PageBody(
      children: [
        PageTitle(s.allVehicles),
        Text(s.activeCount(vehicles.length), style: note),
        const _CareMissing(),
        const SizedBox(height: Space.sm),
        if (ref.watch(careCueProvider(null)) case final cue?) ...[CareCueCard(cue), const SizedBox(height: Space.md)],
        if (spend.partial)
          Notice(
            [
              s.statsPartialHistory,
              if (spend.missing.isNotEmpty) '${s.costArchived} · ${spend.missing.join(', ')}',
            ].join('\n'),
            tone: NoticeTone.information,
          ),
        Well(
          child: Column(
            children: [
              CalendarFace(
                today: today,
                amount: total == null ? null : f.money(total, currency),
                onPressed: () => inspect(StatsTab.costs),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  spacing: 4,
                  children: [
                    Text(
                      dates(span),
                      style: sans(14, color: signal.ink),
                      textAlign: TextAlign.center,
                    ),
                    if (delta != null)
                      Text(
                        '${delta.sign > 0 ? '+' : ''}${f.money(delta, currency)} vs ${dates(previous)}',
                        style: note,
                        textAlign: TextAlign.center,
                      ),
                    if (total == null && !spend.partial) Text(s.costEmpty, style: note, textAlign: TextAlign.center),
                    if (report.categories.isNotEmpty)
                      Text(
                        [s.costCategories, ...report.categories.keys.map((c) => spendCategoryLabel(c, s))].join(' · '),
                        style: note,
                        textAlign: TextAlign.center,
                      ),
                    if (trend.pending) Text(s.costPending, style: note),
                    if (trend.otherCurrency) Text(s.costCurrency, style: note),
                    if (synced != null)
                      Text('${s.syncLast} · ${f.moment(synced)}', style: note, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (distance.distanceKm case final km?) ...[
          const SizedBox(height: Space.sm),
          DashboardMetric(
            title: s.distance,
            value: distance.minimum ? s.atLeast(f.travelled(km)) : f.travelled(km),
            detail: [
              if (distance.vehicles.any((v) => !v.coversWindow)) s.statsChargingPartial,
              if (distance.coveredStart != null &&
                  distance.coveredEnd != null &&
                  (distance.coveredStart != span.start || distance.coveredEnd != span.end))
                s.statsCoveredRange(f.date(distance.coveredStart!.iso), f.date(distance.coveredEnd!.iso)),
              if (distance.estimated) s.statsEstimatedBoundary,
            ].join(' · '),
            onPressed: () => inspect(StatsTab.distance),
          ),
        ],
        if (rate != null) ...[
          const SizedBox(height: Space.sm),
          DashboardMetric(title: s.recordedRate(f.distanceUnit), value: rate, onPressed: () => inspect(StatsTab.costs)),
        ],
        const SizedBox(height: Space.md),
        for (final vehicle in vehicles) comparison(vehicle),
        for (final vehicle in spend.vehicles.values)
          if (vehicle.archivedAt != null &&
              (report.vehicles.containsKey(vehicle.id) ||
                  distance.vehicles.any((v) => v.vehicleId == vehicle.id && v.distanceKm != null)))
            comparison(vehicle),
        SpendingTrend(report: trend, currency: currency, names: names),
        if (records.isNotEmpty) RecentActivity(records, names: names),
        const SizedBox(height: Space.lg),
        ManageVehiclesRow(onPressed: () => context.go(Routes.vehicles)),
        const _Garage(),
      ],
    );
  }
}

class _VehicleDashboard extends ConsumerWidget {
  const _VehicleDashboard(this.vehicle, {super.key});
  final Vehicle vehicle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final latest = ref.watch(latestReadingProvider(vehicle.id));
    final records =
        ref.watch(timelineProvider).value?.where((r) => r.vehicleId == vehicle.id).toList() ?? const <LocalRecord>[];
    final complete = ref.watch(historyCompleteProvider(vehicle.id));
    final cue = ref.watch(careCueProvider(vehicle.id)), gauge = cue == null ? null : CareGauge.of(cue.item);
    final account = ref.watch(accountIdProvider);
    final away =
        latest == null &&
        !complete &&
        account != null &&
        ref.watch(syncProvider(account)).problem == SyncProblem.unreachable;
    return PageBody(
      inset: Space.sm,
      children: [
        const SizedBox(height: 2),
        VehicleIdentity(
          vehicle,
          cue: cue == null || gauge != null ? null : CareCueStrip(cue),
          face: cue != null && gauge != null
              ? CareCueStrip(cue, gauge: gauge)
              : latest != null && ref.watch(distanceForProvider(homePeriod)).distanceKm != null
              ? DistanceFace(vehicle)
              : null,
          below: latest == null
              ? Wrap(
                  spacing: 14,
                  runSpacing: Space.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Drums(wheel: 19),
                    // Other devices may have logged one that has not arrived here.
                    if (complete) Text(strings.noOdometer, style: sans(15, color: signal.muted)),
                  ],
                )
              : _Odometer(latest),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _CareMissing(),
              if (records.isEmpty && complete) ...[
                SectionTitle(strings.vehicleEmptyTitle),
                const SizedBox(height: 3),
                Text(strings.vehicleEmpty, style: sans(15, color: signal.muted)),
                const SizedBox(height: 14),
              ] else
                const SizedBox(height: 18),
              if (away) ...[Notice(strings.historyUnreachable, tone: NoticeTone.problem), const SizedBox(height: 18)],
              if (records.isNotEmpty) ...[
                MonthSummary(records, distance: gauge != null),
                const SizedBox(height: Space.md),
              ],
              ActionButton(
                label: strings.addTitle,
                style: ActionStyle.outlined,
                onPressed: () => openSheet(context, Sheet.add, Routes.home),
              ),
              const SizedBox(height: 18),
              if (records.isNotEmpty) ...[RecentActivity(records), const MetricSettings()],
              ActionRow(
                title: strings.vehicleProfile,
                subtitle: strings.vehicleProfileHint,
                trailing: SignalIcons.right,
                onPressed: () => context.go(Routes.vehicle(vehicle.id)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The latest reading on its wheels, and when it was taken. After a meter change also how far the
/// vehicle went.
class _Odometer extends ConsumerWidget {
  const _Odometer(this.record);
  final LocalRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final value = record.odometer(formats)!;
    final wheels = MergeSemantics(
      child: Wrap(
        spacing: 14,
        runSpacing: Space.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            label: '${strings.odometer}: ${formats.odometerText(value)}',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: Space.sm,
              children: [
                // Real wheels do not round up either.
                Drums(wheel: 19, value: value.truncate().toBigInt()),
                ExcludeSemantics(
                  child: Text(formats.distanceUnit, style: reading(20, height: 1, color: signal.ink)),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(formats.moment(record.occurredAt), style: sans(15, color: signal.muted)),
              ?syncTag(record.syncStatus, strings),
            ],
          ),
        ],
      ),
    );
    final latest = ref.watch(vehicleDistanceProvider(record.vehicleId)).latest;
    final distance = latest?.distance;
    // The same odometer from the start already shows how far the vehicle went.
    if (latest == null || distance == null || !latest.restarted) return wheels;
    final covered = formats.travelled(distance);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        wheels,
        Container(
          margin: const EdgeInsets.only(top: 11),
          padding: const EdgeInsets.only(top: 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: signal.edge)),
          ),
          child: MergeSemantics(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 14,
              children: [
                Text(strings.vehicleDistance, style: sans(15, color: signal.muted)),
                Text(
                  latest.minimum ? strings.atLeast(covered) : covered,
                  style: reading(22, height: 1.2, color: signal.ink),
                ),
              ],
            ),
          ),
        ),
        if (latest.minimum)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Caution(strings.distanceUnknown),
          ),
      ],
    );
  }
}
