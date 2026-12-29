import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show DistanceProblem, MeterChange;
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';

Decimal? exact(Object? value) => value == null ? null : Decimal.parse(value as String);

Observation observed(Map<String, Object?> entry) => Observation(
  id: entry['id']! as String,
  at: DateTime.parse(entry['at']! as String),
  value: exact(entry['value'])!,
  unit: DistanceUnit.values.byName(entry['unit']! as String),
  change: MeterChange.fromJson(entry['change'] ?? 'none'),
  end: exact(entry['end']),
);

/// A reading in January 2026.
Observation on(int day, String value, {MeterChange change = MeterChange.none, String? end, String? id}) => Observation(
  id: id ?? 'day-$day',
  at: DateTime.utc(2026, 1, day),
  value: Decimal.parse(value),
  unit: DistanceUnit.km,
  change: change,
  end: exact(end),
);

void main() {
  group('the cases Python checks too:', () {
    final file = jsonDecode(File('../fixtures/calculations/vehicle_distance.json').readAsStringSync());
    final cases = ((file as Map<String, Object?>)['cases']! as List<Object?>).cast<Map<String, Object?>>();
    test('there are some', () => expect(cases.length, greaterThan(30)));
    for (final example in cases) {
      test(example['name']! as String, () {
        final readings = [
          for (final entry in example['readings']! as List<Object?>) observed(entry! as Map<String, Object?>),
        ];
        for (final order in [readings, readings.reversed]) {
          final result = VehicleDistance.measure(order);
          expect(
            [for (final row in result.readings) (row.reading.id, row.trip, row.distance, row.problem)],
            [
              for (final row in (example['expected']! as List<Object?>).cast<Map<String, Object?>>())
                (row['id'], exact(row['trip']), exact(row['distance']), DistanceProblem.fromJson(row['problem'])),
            ],
          );
          expect(result.latest?.reading.id, example['odometer']);
          expect(result.latest?.distance, exact(example['distance']));
          expect(result.latest?.minimum ?? false, !(example['complete']! as bool));
        }
      });
    }
  });

  test('the odometer stops showing the distance once it changes or falls, not when a reading is set aside', () {
    List<(bool, bool)> flags(List<Observation> readings) => [
      for (final row in VehicleDistance.measure(readings).readings) (row.restarted, row.minimum),
    ];
    expect(flags([on(1, '100'), on(2, '10'), on(3, '120')]), [(false, false), (false, true), (false, true)]);
    expect(flags([on(1, '100'), on(2, '0', change: MeterChange.replacement, end: '110'), on(3, '5')]), [
      (false, false),
      (true, false),
      (true, false),
    ]);
    expect(flags([on(1, '90'), on(2, '100'), on(3, '5')]), [(false, false), (false, false), (true, true)]);
  });

  group('a new reading', () {
    final history = VehicleDistance.measure([
      on(2, '48204'),
      on(5, '48612'),
      on(10, '0', change: MeterChange.replacement, end: '48700'),
      on(20, '312'),
    ]);
    (String, bool)? against(Observation added) => switch (history.contradiction(added)) {
      final found? => (found.neighbour.id, found.below),
      null => null,
    };

    for (final (what, added, expected) in [
      ('between its neighbours fits', on(3, '48300'), null),
      ('equal to a neighbour fits', on(3, '48204'), null),
      ('a tenth below the earlier one does not', on(3, '48203.9'), ('day-2', true)),
      ('a tenth above the later one does not', on(3, '48612.1'), ('day-5', false)),
      ('before all others may be lower', on(1, '5'), null),
      ('before all others may not be higher', on(1, '48205'), ('day-2', false)),
      ('up to the end of the old odometer fits', on(6, '48700'), null),
      ('beyond the end of the old odometer does not', on(6, '48701'), ('day-10', false)),
      ('on the new odometer starts low', on(11, '3'), null),
      ('after all others may not be lower', on(21, '311'), ('day-20', true)),
      ('after all others may be any higher', on(21, '99999'), null),
      (
        'of another new odometer needs an end that fits',
        on(21, '0', change: MeterChange.replacement, end: '320'),
        null,
      ),
      (
        'of another new odometer with too low an end',
        on(21, '0', change: MeterChange.replacement, end: '300'),
        ('day-20', true),
      ),
      ('of another new odometer without its end', on(21, '0', change: MeterChange.replacement), null),
      ('after a rollover fits', on(21, '4', change: MeterChange.rollover, end: '100000'), null),
      (
        'after a rollover below a number it already showed',
        on(21, '4', change: MeterChange.rollover, end: '100'),
        ('day-20', true),
      ),
    ]) {
      test(what, () => expect(against(added), expected));
    }

    test('is not compared with one that was set aside or already broke off', () {
      final odd = VehicleDistance.measure([on(1, '100'), on(3, '9000'), on(5, '200')]);
      expect(odd.contradiction(on(4, '150')), isNull);
      final broken = VehicleDistance.measure([on(1, '90'), on(2, '100'), on(5, '3')]);
      expect(broken.contradiction(on(4, '120')), isNull);
    });
  });
}
