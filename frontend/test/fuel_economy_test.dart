import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show Fuel, MeterChange;
import 'package:odometrix/core/l10n/formats.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';
import 'package:odometrix/features/statistics/domain/fuel_economy.dart';

void main() {
  test('Aggregate before converting to US gallons and miles', () {
    const formats = Formats('en', Units(distance: DistanceUnit.mi, volume: VolumeUnit.gallon));
    expect(formats.fuelEfficiency(Decimal.fromInt(250), Decimal.fromInt(40)), '14.7\u00a0mi/gal');
    expect(formats.fuelUnitPrice(Decimal.fromInt(14), 'USD', Decimal.parse('7.570823568')), r'$7.00/gal');
    expect(formats.fuelUnitPrice(Decimal.one, 'USD', Decimal.zero), isNull);
  });
  final cases = jsonDecode(File('../fixtures/calculations/fuel_economy.json').readAsStringSync()) as List<dynamic>;
  for (final c in cases.cast<Map<String, dynamic>>()) {
    test(c['name'] as String, () {
      final fills = <FuelPurchase>[];
      final observations = <Observation>[];
      for (final (i, row) in (c['fills'] as List<dynamic>).cast<Map<String, dynamic>>().indexed) {
        final at = DateTime.utc(2026, 1, i + 1);
        if (row['km'] case final String km) {
          observations.add(
            Observation(
              id: '$i',
              at: at,
              value: Decimal.parse(km),
              unit: DistanceUnit.km,
              change: MeterChange.fromJson(row['change'] ?? 'none'),
            ),
          );
        }
        fills.add(
          FuelPurchase(
            '$i',
            at,
            Fuel.fromJson({'fill': 'full', 'unit': 'litre', ...row, 'unit_price': row['price']}),
            'IDR',
          ),
        );
      }
      final report = fuelReport(
        fills.reversed,
        VehicleDistance.measure(observations),
        start: DateTime.utc(2026, 1, c['start'] as int? ?? 1),
      );
      expect(report.distanceKm?.toString(), c['km']);
      expect(report.litres?.toString(), c['litres']);
      expect(report.intervals.map((r) => r.grade), c['grades']);
      expect(report.intervals.map((r) => r.fills.map((f) => f.id)), c['sources']);
      expect(report.prices.map((p) => [p.grade, p.amount.toString(), p.litres.toString()]), c['prices'] ?? <Object>[]);
    });
  }
}
