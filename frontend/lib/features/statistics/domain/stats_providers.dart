import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle;
import '../../../core/clock.dart';
import '../../../core/storage/local_database.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import 'period_distance.dart';
import 'stats_period.dart';

/// The four top-level tabs inside Stats.
enum StatsTab { costs, energy, distance, maintenance }

/// Open Distance first and remember the selected tab for this session.
final statsTabProvider = NotifierProvider<StatsTabController, StatsTab>(StatsTabController.new);

class StatsTabController extends Notifier<StatsTab> {
  @override
  StatsTab build() {
    ref.watch(accountIdProvider);
    return StatsTab.distance;
  }

  void choose(StatsTab tab) => state = tab;
}

/// Whether All vehicles mode in Stats excludes archived vehicles.
final statsActiveOnlyProvider = NotifierProvider<StatsActiveOnlyController, bool>(StatsActiveOnlyController.new);

class StatsActiveOnlyController extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(accountIdProvider);
    return false;
  }

  void toggle() => state = !state;
  void set(bool value) => state = value;
}

/// Vehicles included in the current Stats scope.
final statsVehiclesProvider = Provider.autoDispose<List<Vehicle>>((ref) {
  final chosen = ref.watch(chosenVehicleProvider);
  if (chosen != null) return [chosen];
  final all = ref.watch(vehicleListProvider).value ?? const <Vehicle>[];
  final activeOnly = ref.watch(statsActiveOnlyProvider);
  return activeOnly
      ? [
          for (final v in all)
            if (v.archivedAt == null) v,
        ]
      : all;
});

/// Whether offline history on this device is incomplete for the current Stats scope.
final statsHistoryIncompleteProvider = Provider.autoDispose<bool>((ref) {
  final chosen = ref.watch(chosenVehicleProvider);
  if (chosen != null) return !ref.watch(historyCompleteProvider(chosen.id));

  final activeOnly = ref.watch(statsActiveOnlyProvider);
  if (!activeOnly) return !ref.watch(historyCompleteProvider(null));

  if (!ref.watch(timelineProvider).hasValue || ref.watch(lastSyncedProvider).value == null) {
    return true;
  }
  final activeIds = {for (final v in ref.watch(vehiclesProvider)) v.id};
  return ref.watch(historyGapsProvider).any((gap) => activeIds.contains(gap.vehicleId));
});

/// Period distance analytics computed locally from Drift records for the current Stats scope.
final periodDistanceProvider = Provider.autoDispose(
  (ref) => ref.watch(distanceForProvider(ref.watch(statsPeriodProvider))),
);

final distanceForProvider = Provider.autoDispose.family<PeriodDistance, PeriodSelection>((ref, selection) {
  final vehicles = ref.watch(statsVehiclesProvider);
  final records = ref.watch(timelineProvider).value ?? const <LocalRecord>[];
  final now = ref.watch(clockProvider)().toLocal();
  final today = CalendarDate.fromDateTime(now);
  final span = selection.resolve(today);
  final activeOnly = ref.watch(chosenVehicleProvider) == null && ref.watch(statsActiveOnlyProvider);

  final byVehicle = <String, List<Observation>>{for (final v in vehicles) v.id: []};
  for (final record in records) {
    final bucket = byVehicle[record.vehicleId];
    if (bucket == null) continue;
    if (record.observation case final obs?) bucket.add(obs);
  }

  final inputs = [
    for (final v in vehicles)
      VehicleInput(
        id: v.id,
        name: v.name,
        observations: byVehicle[v.id] ?? const [],
        purchasedAt: CalendarDate.tryParse(v.purchasedAt),
        soldAt: CalendarDate.tryParse(v.soldAt),
        archivedAt: v.archivedAt,
      ),
  ];

  return computePeriodDistance(
    inputs,
    start: span?.start,
    end: span?.end,
    activeOnly: activeOnly,
    calendar: const PeriodCalendar.local(),
  );
});
