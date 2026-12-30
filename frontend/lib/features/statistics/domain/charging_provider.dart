import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle, UnitEnum;
import '../../../core/clock.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../capture/domain/charging.dart';
import '../../history/domain/timeline.dart';
import 'charging_usage.dart';
import 'period_distance.dart';
import 'stats_period.dart';
import 'stats_providers.dart';

typedef ChargingReport = ({
  Vehicle vehicle,
  VehiclePeriodDistance distance,
  ChargingUsage usage,
  List<LocalRecord> sources,
});

EnergyEntry _entry(LocalRecord record) {
  final fuel = record.fuel;
  final quantity = fuel?.volume ?? record.session?.energyKwh;
  final factor = fuel?.unit == UnitEnum.gallon ? Decimal.parse('3.785411784') : Decimal.one;
  return EnergyEntry(
    atMs: record.occurredAt.millisecondsSinceEpoch,
    charging: record.chargingJson != null,
    quantity: quantity == null ? null : Decimal.parse(quantity) * factor,
    cost: record.totalAmount == null ? null : Decimal.parse(record.totalAmount!),
    currency: record.currency,
    missed: fuel?.missed ?? false,
  );
}

bool _included(Vehicle vehicle, DateSpan? span, DateTime at) {
  final day = CalendarDate.fromDateTime(at.toLocal());
  if (span != null && (day < span.start || day > span.end)) return false;
  final purchase = CalendarDate.tryParse(vehicle.purchasedAt);
  if (purchase != null && day < purchase) return false;
  final sale = CalendarDate.tryParse(vehicle.soldAt);
  if (sale != null) return day <= sale;
  return vehicle.archivedAt == null || !at.isAfter(vehicle.archivedAt!);
}

final chargingReportsProvider = Provider.autoDispose(
  (ref) => ref.watch(chargingForProvider(ref.watch(statsPeriodProvider))),
);

final chargingForProvider = Provider.autoDispose.family<List<ChargingReport>, PeriodSelection>((ref, selection) {
  final vehicles = {for (final v in ref.watch(statsVehiclesProvider)) v.id: v};
  final span = selection.resolve(CalendarDate.fromDateTime(ref.watch(clockProvider)().toLocal()));
  final distance = ref.watch(distanceForProvider(selection));
  final incomplete = ref.watch(statsHistoryIncompleteProvider);
  final records = ref.watch(timelineProvider).value ?? const <LocalRecord>[];
  final byVehicle = <String, List<LocalRecord>>{};
  for (final record in records) {
    if (record.fuelJson == null && record.chargingJson == null) continue;
    final vehicle = vehicles[record.vehicleId];
    if (vehicle == null || !_included(vehicle, span, record.occurredAt)) continue;
    (byVehicle[vehicle.id] ??= []).add(record);
  }
  final reports = <ChargingReport>[];
  for (final d in distance.vehicles) {
    final v = vehicles[d.vehicleId]!;
    final sources = byVehicle[v.id];
    if (sources == null) continue;
    final usage = ChargingUsage(sources.map(_entry).toList(), v.powertrain, d, incomplete: incomplete);
    reports.add((vehicle: v, distance: d, usage: usage, sources: sources));
  }
  return reports;
});
