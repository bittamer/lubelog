import 'package:decimal/decimal.dart';
import 'package:rational/rational.dart';

import '../../../core/api/generated/odometrix_api.dart' show Powertrain;
import 'period_distance.dart';

class EnergyEntry {
  const EnergyEntry({
    required this.atMs,
    required this.charging,
    required this.quantity,
    required this.cost,
    required this.currency,
    this.missed = false,
  });
  final int atMs;
  final bool charging, missed;

  /// kWh for charging, litres for fuel.
  final Decimal? quantity, cost;
  final String currency;
}

Decimal? _known(Iterable<Decimal?> amounts) {
  Decimal? sum;
  for (final amount in amounts.nonNulls) {
    sum = (sum ?? Decimal.zero) + amount;
  }
  return sum;
}

/// Recorded inputs for one vehicle in the selected ownership window.
class ChargingUsage {
  ChargingUsage(
    List<EnergyEntry> entries,
    Powertrain powertrain,
    VehiclePeriodDistance distance, {
    required bool incomplete,
  }) {
    final charges = entries.where((e) => e.charging);
    final fills = entries.where((e) => !e.charging);
    kwh = _known(charges.map((e) => e.quantity));
    litres = _known(fills.map((e) => e.quantity));
    final currencies = {
      for (final e in entries)
        if (e.cost != null) e.currency,
    };
    currency = currencies.length == 1 ? currencies.single : null;
    chargingCost = currency == null ? null : _known(charges.map((e) => e.cost));
    fuelCost = currency == null ? null : _known(fills.map((e) => e.cost));
    cost = _known([fuelCost, chargingCost]);

    final start = distance.coveredStartMs, end = distance.coveredEndMs;
    final km = distance.distanceKm;
    final covered =
        !incomplete &&
        !distance.hasDiscontinuity &&
        start != null &&
        end != null &&
        entries.every((e) => start <= e.atMs && e.atMs <= end && !e.missed);
    final denominator = covered && km != null && km > Decimal.zero ? km.toRational() : null;
    final priced = cost != null && entries.every((e) => e.cost != null);
    final measured = entries.every((e) => e.quantity != null);
    matchedDistance = denominator != null;
    final missingSource = powertrain == Powertrain.plugInHybrid && (charges.isEmpty || fills.isEmpty);
    costPerKm = priced && denominator != null ? cost!.toRational() / denominator : null;
    kmPerKwh =
        denominator != null &&
            powertrain == Powertrain.batteryElectric &&
            fills.isEmpty &&
            measured &&
            kwh != null &&
            kwh! > Decimal.zero
        ? denominator / kwh!.toRational()
        : null;
    partial = denominator == null || !priced || !measured || missingSource;
  }

  late final Decimal? litres, kwh, fuelCost, chargingCost, cost;
  late final String? currency;
  late final Rational? costPerKm, kmPerKwh;
  late final bool partial, matchedDistance;
}
