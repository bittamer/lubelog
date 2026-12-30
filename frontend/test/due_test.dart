import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show RepeatPeriod;
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/care/domain/completion.dart';
import 'package:odometrix/features/care/domain/due.dart';
import 'package:odometrix/features/care/domain/recurrence.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart' show CalendarDate;

import 'vehicle_distance_test.dart' show exact, observed;

typedef _Json = Map<String, Object?>;

List<_Json> _cases(String name) {
  final file = jsonDecode(File('../fixtures/calculations/$name.json').readAsStringSync()) as _Json;
  return (file['cases']! as List<Object?>).cast<_Json>();
}

(Decimal, DistanceUnit)? _distance(Object? entered) => switch (entered) {
  {'value': final String value, 'unit': final String unit} => (Decimal.parse(value), DistanceUnit.values.byName(unit)),
  _ => null,
};

Mark? _mark(Object? entered) => switch (_distance(entered)) {
  (final value, final unit) => Mark(
    value,
    unit,
    DateTime.parse((entered! as _Json)['set_at'] as String? ?? '2026-12-01T00:00:00Z'),
  ),
  null => null,
};

Rule? _rule(_Json? data) {
  if (data == null) return null;
  final distance = _distance(data['distance']);
  return Rule(
    every: data['every'] as int?,
    period: data['period'] == null ? null : RepeatPeriod.fromJson(data['period']),
    distance: distance?.$1,
    unit: distance?.$2,
    fixed: data['fixed'] as bool? ?? false,
  );
}

CalendarDate? _day(Object? iso) => iso == null ? null : CalendarDate.parse(iso as String);

void main() {
  final completed = jsonDecode(File('../fixtures/calculations/completion_next.json').readAsStringSync()) as _Json;

  test('every device names the next occurrence as the server does', () {
    final ids = completed['ids']! as _Json;
    expect(ids, hasLength(2));
    ids.forEach((reminder, next) => expect(followingId(reminder), next));
  });

  group('what a finished occurrence leaves:', () {
    for (final example in _cases('completion_next')) {
      test(example['name']! as String, () {
        final rows = [
          for (final (index, row) in (example['readings']! as List<Object?>).cast<_Json>().indexed)
            {...row, 'id': '$index'},
        ];
        final done = example['done']! as _Json, target = example['target']! as _Json;
        final read = done['reading'] as int?, next = example['next']! as _Json;
        final found = following(
          _rule(example['rule']! as _Json)!,
          target: _day(target['date']),
          mark: _mark(target['odometer']),
          anchor: _day(example['anchor']),
          doneOn: _day(done['on'])!,
          done: read == null ? null : _mark({...rows[read], 'set_at': rows[read]['at']}),
          readingId: '$read',
          distance: VehicleDistance.measure([for (final row in rows) observed(row)]),
        );
        expect(
          (found.date?.iso, found.mark == null ? null : (found.mark!.value, found.mark!.unit), found.anchor?.iso),
          (next['date'], _distance(next['odometer']), next['anchor']),
        );
      });
    }
  });

  final due = _cases('reminder_due'), next = _cases('schedule_next');
  test('there are some', () => expect([due.length > 40, next.length > 20], [true, true]));

  group('what makes work due:', () {
    for (final example in due) {
      test(example['name']! as String, () {
        final ahead = _distance(example['warn_distance']);
        final found = Due.measure(
          date: example['date'] as String?,
          mark: _mark(example['odometer']),
          rule: _rule(example['repeat'] as _Json?),
          warnDays: example['warn_days'] as int?,
          warnKm: ahead?.$2.toKm(ahead.$1).round(scale: 1),
          today: DateTime.parse('${example['today']} 23:30'),
          distance: VehicleDistance.measure([
            for (final entry in example['readings']! as List<Object?>) observed(entry! as _Json),
          ]),
          staleAfter: example['stale_after'] as int? ?? Due.staleAfterDays,
        );
        final status = {
          'planned': DueStatus.planned,
          'on_track': DueStatus.onTrack,
          'due_soon': DueStatus.dueSoon,
          'due': DueStatus.due,
          'overdue': DueStatus.overdue,
        }[example['status']];
        expect(found.status, status);
        expect(found.days, example['days']);
        expect(found.km, exact(example['km']));
        expect([if (found.dateCounts) 'date', if (found.distanceCounts) 'distance'], example['counts']);
        expect(found.atMost, example['at_most'] ?? false);
        if (example.containsKey('stale')) {
          expect((found.readingDays, found.stale), (example['reading_days'], example['stale']));
        }
      });
    }
  });

  group('when it is due next:', () {
    for (final example in next) {
      test(example['name']! as String, () {
        final rule = _rule(example['rule']! as _Json)!, done = example['done']! as _Json;
        final target = example['target'] as _Json? ?? const {}, expected = example['next']! as _Json;
        final date = rule.nextDate(
          CalendarDate.parse(done['on']! as String),
          target: CalendarDate.tryParse(target['date'] as String?),
          anchor: CalendarDate.tryParse(example['anchor'] as String?),
        );
        final mark = rule.nextMark(
          _mark(done['odometer']),
          target: _mark(target['odometer']),
          leftKm: exact(example['left_km']),
        );
        expect(date?.iso, expected['date']);
        expect(
          (mark?.value, mark?.unit),
          switch (_distance(expected['odometer'])) {
            (final value, final unit) => (value, unit),
            null => (null, null),
          },
        );
      });
    }
  });

  test('a long gap is no long search', () {
    const daily = Rule(every: 1, period: RepeatPeriod.day, fixed: true);
    final next = daily.nextDate(const CalendarDate(2026, 12, 29), target: const CalendarDate(1, 1, 1));
    expect(next?.iso, '2026-12-30');
  });
}
