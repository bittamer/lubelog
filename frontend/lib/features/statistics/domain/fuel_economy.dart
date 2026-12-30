import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart' show Fuel, FillEnum, UnitEnum, CalculatedEnum;
import '../../history/domain/vehicle_distance.dart';

class FuelPurchase {
  const FuelPurchase(this.id, this.at, this.fuel, this.currency, {this.total});
  final String id, currency;
  final DateTime at;
  final Fuel fuel;
  final Decimal? total;

  Decimal? get litres {
    final volume = fuel.volume;
    if (volume == null) return null;
    return Decimal.parse(volume) * (fuel.unit == UnitEnum.gallon ? Decimal.parse('3.785411784') : Decimal.one);
  }

  Decimal? get pricedAmount {
    if (fuel.calculated == CalculatedEnum.unitPrice && total != null) return total;
    final price = fuel.unitPrice;
    if (price == null || fuel.volume == null) return null;
    return Decimal.parse(price) * Decimal.parse(fuel.volume!);
  }
}

class TankInterval {
  TankInterval(this.distanceKm, this.fills, this.grade);
  final Decimal distanceKm;
  final List<FuelPurchase> fills;
  late final litres = _sum(fills.skip(1).map((f) => f.litres!));
  final String? grade;
}

Decimal _sum(Iterable<Decimal> values) => values.fold(Decimal.zero, (a, b) => a + b);

class PumpPrice {
  PumpPrice(this.grade, this.currency, this.fills);
  final String grade, currency;
  final List<FuelPurchase> fills;
  late final amount = _sum(fills.map((f) => f.pricedAmount!));
  late final litres = _sum(fills.map((f) => f.litres!));
}

class FuelSummary {
  FuelSummary(this.intervals, this.prices);
  final List<TankInterval> intervals;
  final List<PumpPrice> prices;
  late final byGrade = _groups();
  Map<String?, FuelSummary> _groups() {
    final groups = <String?, List<TankInterval>>{};
    for (final interval in intervals) {
      (groups[interval.grade] ??= []).add(interval);
    }
    return groups.map((grade, items) => MapEntry(grade, FuelSummary(items, const [])));
  }

  late final distanceKm = intervals.isEmpty ? null : _sum(intervals.map((i) => i.distanceKm));
  late final litres = intervals.isEmpty ? null : _sum(intervals.map((i) => i.litres));
}

/// Attribute a complete interval to its closing fill. Never filter out a
/// purchase by grade or period before establishing the tank boundaries.
FuelSummary fuelReport(
  Iterable<FuelPurchase> fills,
  VehicleDistance distance, {
  DateTime? start,
  DateTime? end,
  bool economy = true,
}) {
  final points = <String, (int, Decimal)>{};
  var segment = 0;
  for (final row in distance.readings) {
    if (!row.counted) continue;
    if (row.trip == null) segment++;
    points[row.reading.id] = (segment, row.distance!);
  }
  final names = <String, String>{};
  String grade(FuelPurchase f) {
    final name = f.fuel.grade.trim();
    return names.putIfAbsent(name.toLowerCase(), () => name);
  }

  final intervals = <TankInterval>[];
  final prices = <(String, String), List<FuelPurchase>>{};
  var chain = <FuelPurchase>[];
  final ordered = fills.toList()
    ..sort((a, b) => a.at.isAtSameMomentAs(b.at) ? a.id.compareTo(b.id) : a.at.compareTo(b.at));
  for (final f in ordered) {
    if (end != null && !f.at.isBefore(end)) break;
    final name = grade(f);
    final included = start == null || !f.at.isBefore(start);
    if (included && f.pricedAmount != null && f.litres != null) {
      (prices[(name, f.currency)] ??= []).add(f);
    }
    if (!economy) continue;
    if (f.fuel.missed || f.litres == null) chain = [];
    if (chain.isNotEmpty) chain.add(f);
    if (f.fuel.fill != FillEnum.full) continue;
    final point = points[f.id];
    if (included && chain.isNotEmpty && point != null) {
      final previous = points[chain.first.id]!;
      final km = point.$2 - previous.$2;
      if (previous.$1 == point.$1 && km > Decimal.zero) {
        final grades = chain.skip(1).map(grade).toSet();
        intervals.add(TankInterval(km, chain, grades.length == 1 ? grades.single : null));
      }
    }
    chain = point == null ? [] : [f];
  }
  return FuelSummary(intervals, [
    for (final entry in prices.entries) PumpPrice(entry.key.$1, entry.key.$2, entry.value),
  ]);
}
