import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show Vehicle, Powertrain;
import '../../../core/clock.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../history/domain/timeline.dart';
import 'fuel_economy.dart';
import 'stats_period.dart';
import 'stats_providers.dart';

final statsFuelProvider = Provider.autoDispose((ref) => ref.watch(fuelForProvider(ref.watch(statsPeriodProvider))));

final fuelForProvider = Provider.autoDispose.family<Map<Vehicle, FuelSummary>, PeriodSelection>((ref, selection) {
  final today = CalendarDate.fromDateTime(ref.watch(clockProvider)().toLocal());
  final span = selection.resolve(today);
  final start = span?.start.asLocal, end = span?.end.addDays(1).asLocal;
  final byVehicle = <String, List<FuelPurchase>>{};
  for (final r in ref.watch(timelineProvider).value ?? const <LocalRecord>[]) {
    if (r.fuel case final fuel?) {
      (byVehicle[r.vehicleId] ??= []).add(
        FuelPurchase(
          r.clientId,
          r.occurredAt,
          fuel,
          r.currency,
          total: r.totalAmount == null ? null : Decimal.parse(r.totalAmount!),
        ),
      );
    }
  }
  final results = <Vehicle, FuelSummary>{};
  for (final vehicle in ref.watch(statsVehiclesProvider)) {
    if (vehicle.powertrain == Powertrain.batteryElectric) continue;
    final purchased = CalendarDate.tryParse(vehicle.purchasedAt)?.asLocal;
    final sold = CalendarDate.tryParse(vehicle.soldAt)?.addDays(1).asLocal ?? vehicle.archivedAt;
    final fills = (byVehicle[vehicle.id] ?? const <FuelPurchase>[]).where(
      (f) => (purchased == null || !f.at.isBefore(purchased)) && (sold == null || f.at.isBefore(sold)),
    );
    if (!fills.any((f) => (start == null || !f.at.isBefore(start)) && (end == null || f.at.isBefore(end)))) continue;
    results[vehicle] = fuelReport(
      fills,
      ref.watch(vehicleDistanceProvider(vehicle.id)),
      start: start,
      end: end,
      economy: vehicle.powertrain != Powertrain.plugInHybrid && ref.watch(historyCompleteProvider(vehicle.id)),
    );
  }
  return results;
});
