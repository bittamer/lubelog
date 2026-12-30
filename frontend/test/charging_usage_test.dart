import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show Powertrain;
import 'package:odometrix/features/statistics/domain/charging_usage.dart';
import 'package:odometrix/features/statistics/domain/period_distance.dart';

Decimal? amount(Object? value) => value == null ? null : Decimal.parse(value as String);

void main() {
  final cases = jsonDecode(File('../fixtures/calculations/charging_usage.json').readAsStringSync()) as List;
  for (final item in cases.cast<Map<String, dynamic>>()) {
    test(item['name'] as String, () {
      final distance = VehiclePeriodDistance(
        vehicleId: 'v',
        name: 'Car',
        archived: false,
        estimated: false,
        minimum: false,
        hasDiscontinuity: item['gap'] == true,
        coveredStart: null,
        coveredEnd: null,
        coveredStartMs: 0,
        coveredEndMs: 100,
        distanceKm: amount(item['km']),
      );
      final usage = ChargingUsage(
        [
          for (final e in (item['entries'] as List).cast<Map<String, dynamic>>())
            EnergyEntry(
              atMs: e['at'] as int? ?? 50,
              charging: !e.containsKey('litres'),
              quantity: amount(e['litres'] ?? e['kwh']),
              cost: amount(e['cost']),
              currency: e['currency'] as String? ?? 'USD',
              missed: e['missed'] == true,
            ),
        ],
        Powertrain.fromJson(item['powertrain']),
        distance,
        incomplete: item['offline'] == true,
      );
      final expected = item['expected'] as List;
      expect([usage.litres, usage.kwh, usage.fuelCost, usage.chargingCost, usage.cost], expected.take(5).map(amount));
      expect(usage.costPerKm, amount(expected[5])?.toRational());
      expect(usage.kmPerKwh, amount(expected[6])?.toRational());
      expect(usage.partial, expected[7]);
    });
  }
}
