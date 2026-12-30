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
import '../../garage/presentation/personal_garage_panel.dart';
import '../../history/domain/timeline.dart';
import '../../history/presentation/record_row.dart';
import '../../statistics/domain/stats_providers.dart';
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

class _AllVehicles extends ConsumerWidget {
  const _AllVehicles(this.vehicles);
  final List<Vehicle> vehicles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    return PageBody(
      children: [
        PageTitle(strings.allVehicles),
        Text(strings.activeCount(vehicles.length), style: sans(13, color: Signal.of(context).muted)),
        const SizedBox(height: Space.md),
        for (final vehicle in vehicles)
          VehicleRow(
            vehicle,
            trailing: SignalIcons.right,
            onPressed: () => ref.read(vehicleChoiceProvider.notifier).choose(vehicle.id),
          ),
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
          face: latest != null && ref.watch(distanceForProvider(homePeriod)).distanceKm != null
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
              if (records.isEmpty && complete) ...[
                SectionTitle(strings.vehicleEmptyTitle),
                const SizedBox(height: 3),
                Text(strings.vehicleEmpty, style: sans(15, color: signal.muted)),
                const SizedBox(height: 14),
              ] else
                const SizedBox(height: 18),
              if (away) ...[Notice(strings.historyUnreachable, tone: NoticeTone.problem), const SizedBox(height: 18)],
              if (records.isNotEmpty) ...[MonthSummary(records), const SizedBox(height: Space.md)],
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
