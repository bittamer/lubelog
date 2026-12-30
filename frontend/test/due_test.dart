import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show ReadingUnit, SavedDueOdometer;
import 'package:odometrix/features/care/domain/due.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';

import 'vehicle_distance_test.dart' show exact, observed;

void main() {
  final file = jsonDecode(File('../fixtures/calculations/reminder_due.json').readAsStringSync());
  final cases = ((file as Map<String, Object?>)['cases']! as List<Object?>).cast<Map<String, Object?>>();
  test('there are some', () => expect(cases.length, greaterThan(15)));
  for (final example in cases) {
    test(example['name']! as String, () {
      final odometer = example['odometer'] as Map<String, Object?>?;
      final due = Due.of(
        date: example['date'] as String?,
        odometer: odometer == null
            ? null
            : SavedDueOdometer(
                enteredValue: odometer['value']! as String,
                enteredUnit: ReadingUnit.fromJson(odometer['unit']),
                odometerKm: odometer['value']! as String,
                setAt: DateTime.parse(odometer['set_at']! as String),
              ),
        today: DateTime.parse('${example['today']} 23:30'),
        distance: VehicleDistance.measure([
          for (final entry in example['readings']! as List<Object?>) observed(entry! as Map<String, Object?>),
        ]),
      );
      final status = {
        'planned': DueStatus.planned,
        'on_track': DueStatus.onTrack,
        'due_soon': DueStatus.dueSoon,
        'due': DueStatus.due,
        'overdue': DueStatus.overdue,
      }[example['status']];
      expect(due.status, status);
      expect(due.days, example['days']);
      expect(due.km, exact(example['km']));
      expect([if (due.dateCounts) 'date', if (due.distanceCounts) 'distance'], example['counts']);
      expect(due.atMost, example['at_most'] ?? false);
    });
  }
}
