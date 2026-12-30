import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show AnalyticsGranularity, MeterChange, StatsPeriod;
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';
import 'package:odometrix/features/statistics/domain/period_distance.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart';

Decimal? _exact(Object? value) => value == null ? null : Decimal.parse(value as String);

CalendarDate? _date(Object? value) => value == null ? null : CalendarDate.parse(value as String);

Observation _observed(Map<String, Object?> entry) => Observation(
  id: entry['id']! as String,
  at: DateTime.parse(entry['at']! as String),
  value: _exact(entry['value'])!,
  unit: DistanceUnit.values.byName(entry['unit']! as String),
  change: MeterChange.fromJson(entry['change'] ?? 'none'),
  end: _exact(entry['end']),
);

VehicleInput _vehicle(Map<String, Object?> entry, {required bool reverseReadings}) {
  final raw = (entry['readings']! as List<Object?>).cast<Map<String, Object?>>();
  final ordered = reverseReadings ? raw.reversed : raw;
  final archived = entry['archived_at'] as String?;
  return VehicleInput(
    id: entry['id']! as String,
    name: (entry['name'] as String?) ?? entry['id']! as String,
    purchasedAt: _date(entry['purchased_at']),
    soldAt: _date(entry['sold_at']),
    archivedAt: archived == null ? null : DateTime.parse(archived),
    observations: [for (final r in ordered) _observed(r)],
  );
}

void main() {
  group('the period distance cases Python checks too:', () {
    final file = jsonDecode(File('../fixtures/calculations/period_distance.json').readAsStringSync());
    final cases = ((file as Map<String, Object?>)['cases']! as List<Object?>).cast<Map<String, Object?>>();
    test('there are cases', () => expect(cases.length, greaterThanOrEqualTo(20)));
    for (final example in cases) {
      test(example['name']! as String, () {
        final offsetMinutes = (example['utc_offset_minutes'] as int?) ?? 0;
        final calendar = offsetMinutes == 0
            ? const PeriodCalendar.utc()
            : PeriodCalendar.offset(Duration(minutes: offsetMinutes));
        final activeOnly = (example['active_only'] as bool?) ?? false;
        final expected = example['expected']! as Map<String, Object?>;
        final expectedBuckets = (expected['buckets']! as List<Object?>).cast<Map<String, Object?>>();

        for (final reverse in [false, true]) {
          final vehicles = [
            for (final v in (example['vehicles']! as List<Object?>).cast<Map<String, Object?>>())
              _vehicle(v, reverseReadings: reverse),
          ];
          final result = computePeriodDistance(
            vehicles,
            start: _date(example['start']),
            end: _date(example['end']),
            activeOnly: activeOnly,
            calendar: calendar,
          );
          expect(result.distanceKm, _exact(expected['distance_km']));
          expect(result.estimated, expected['estimated']);
          expect(result.minimum, expected['minimum']);
          expect(result.hasDiscontinuity, expected['has_discontinuity']);
          expect(result.coveredStart, _date(expected['covered_start']));
          expect(result.coveredEnd, _date(expected['covered_end']));
          expect(result.granularity, AnalyticsGranularity.fromJson(expected['granularity']));
          expect([
            for (final b in result.buckets)
              {
                'start': b.start.iso,
                'end': b.end.iso,
                'distance_km': b.distanceKm?.toString(),
                'estimated': b.estimated,
                'minimum': b.minimum,
              },
          ], expectedBuckets);
        }
      });
    }
  });

  group('period presets, encoding and granularity:', () {
    test('presets resolve identically to Python', () {
      const today = CalendarDate(2026, 12, 30);
      expect(resolvePeriod(StatsPeriod.thisMonth, today), const DateSpan(CalendarDate(2026, 12, 1), today));
      expect(
        resolvePeriod(StatsPeriod.lastMonth, today),
        const DateSpan(CalendarDate(2026, 11, 1), CalendarDate(2026, 11, 30)),
      );
      expect(resolvePeriod(StatsPeriod.last3Months, today), const DateSpan(CalendarDate(2026, 10, 1), today));
      expect(resolvePeriod(StatsPeriod.last6Months, today), const DateSpan(CalendarDate(2026, 7, 1), today));
      expect(resolvePeriod(StatsPeriod.last12Months, today), const DateSpan(CalendarDate(2026, 1, 1), today));
      expect(resolvePeriod(StatsPeriod.thisYear, today), const DateSpan(CalendarDate(2026, 1, 1), today));
      expect(resolvePeriod(StatsPeriod.allTime, today), isNull);

      const jan = CalendarDate(2026, 1, 15);
      expect(
        resolvePeriod(StatsPeriod.lastMonth, jan),
        const DateSpan(CalendarDate(2025, 12, 1), CalendarDate(2025, 12, 31)),
      );
      expect(resolvePeriod(StatsPeriod.last6Months, jan), const DateSpan(CalendarDate(2025, 8, 1), jan));
    });

    test('granularity thresholds match Python', () {
      expect(
        chooseGranularity(const DateSpan(CalendarDate(2026, 1, 1), CalendarDate(2026, 1, 31))),
        AnalyticsGranularity.daily,
      );
      expect(
        chooseGranularity(const DateSpan(CalendarDate(2026, 1, 1), CalendarDate(2026, 2, 1))),
        AnalyticsGranularity.weekly,
      );
      expect(
        chooseGranularity(const DateSpan(CalendarDate(2026, 1, 1), CalendarDate(2026, 4, 30))),
        AnalyticsGranularity.weekly,
      );
      expect(
        chooseGranularity(const DateSpan(CalendarDate(2026, 1, 1), CalendarDate(2026, 5, 1))),
        AnalyticsGranularity.monthly,
      );
      expect(
        chooseGranularity(const DateSpan(CalendarDate(2024, 1, 1), CalendarDate(2025, 12, 31))),
        AnalyticsGranularity.monthly,
      );
      expect(
        chooseGranularity(const DateSpan(CalendarDate(2024, 1, 1), CalendarDate(2026, 1, 1))),
        AnalyticsGranularity.yearly,
      );
    });

    test('period selection round-trips through preferences encoding', () {
      for (final preset in StatsPeriod.values) {
        if (preset == StatsPeriod.custom) continue;
        final sel = PeriodSelection.preset(preset);
        expect(PeriodSelection.decode(sel.encode()), sel);
      }
      final custom = PeriodSelection.custom(const CalendarDate(2026, 2, 1), const CalendarDate(2026, 4, 15));
      expect(custom.encode(), 'custom:2026-02-01..2026-04-15');
      expect(PeriodSelection.decode(custom.encode()), custom);
      expect(PeriodSelection.decode('custom:2026-04-15..2026-02-01'), isNull);
      expect(PeriodSelection.decode('bogus'), isNull);
    });
  });
}
