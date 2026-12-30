import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';
import 'package:odometrix/features/statistics/domain/maintenance_stats.dart';

import 'support.dart';

final fixture =
    jsonDecode(File('../fixtures/calculations/maintenance_stats.json').readAsStringSync()) as Map<String, dynamic>;

String noon(Object? date) => DateTime.parse('${date}T12:00:00').toUtc().toIso8601String();

FakeServer server() {
  final latest = fixture['latest'] as Map<String, dynamic>;
  final records = <Map<String, Object?>>[];
  for (final row in (fixture['visits'] as List).cast<Map<String, dynamic>>()) {
    final km = row['km'] as String?;
    records.add({
      ...readingRecord('visit${records.length}', at: noon(row['date']), value: km ?? '0'),
      'description': row['description'],
      'record_type': 'maintenance',
      'maintenance': {
        'category': 'service',
        'tags': row['tags'] ?? <String>[],
        'items': [
          for (final name in row['items'] as List? ?? []) {'description': name, 'amount': '5'},
        ],
      },
      'total_amount': row['total'],
      'currency': row['total'] == null ? '' : 'IDR',
      if (km == null) 'reading': null,
    });
  }
  records.add(readingRecord('latest', at: noon(latest['date']), value: latest['km'] as String));
  return FakeServer(signedIn: true, vehicles: [xsr], records: records);
}

void main() {
  testWidgets('Incomplete history hides intervals until the scope is complete', (tester) async {
    final api = FakeServer(
      signedIn: true,
      vehicles: [
        xsr,
        avanza,
        {...vario, 'archived_at': '2024-04-10T00:00:00Z'},
      ],
      records: [
        ...server().records,
        readingRecord('reset', at: noon('2024-06-15'), change: 'replacement', value: '0'),
        {...server().records.first, 'vehicle_id': 'v', 'client_id': 'old', 'id': 'server-old'},
      ],
    );
    final container = await launch(tester, api, at: '/stats', now: DateTime(2024, 6, 30, 18));
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-maintenance')));
    expect(find.textContaining('Offline history'), findsOneWidget);
    expect(find.textContaining('18 days'), findsNothing);
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    expect(find.textContaining('18 days'), findsOneWidget);
    expect(container.read(maintenanceStatsProvider('')).vehicles.single.km, isNull);
    await tapVisible(tester, find.byKey(const ValueKey('stats-period-button')));
    await tapVisible(tester, find.text('This month'));
    expect(container.read(maintenanceStatsProvider('')).history.length, 1);
  });

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Task history and source invoice at phone width in ${theme.name}', (tester) async {
      final container = await launch(
        tester,
        server(),
        at: '/stats',
        now: DateTime(2024, 6, 30, 18),
        theme: theme,
        size: const Size(280, 760),
      );
      await tapVisible(tester, find.byKey(const ValueKey('stats-tab-maintenance')));
      await tapVisible(tester, find.text('All tasks'));
      await tapVisible(tester, find.text('Oil').last);
      final stats = container.read(maintenanceStatsProvider('oil'));
      final expected = fixture['expected'] as Map<String, dynamic>;
      expect(stats.history.length, expected['visits']);
      expect(stats.totals.total.toString(), expected['total']);
      expect(stats.totals.unknown, expected['unknown']);
      expect(stats.history.map((v) => v.days), expected['days']);
      expect(stats.history.map((v) => v.km?.toStringAsFixed(1)), expected['km']);
      expect(stats.vehicles.single.days, expected['since_days']);
      expect(stats.vehicles.single.km?.toStringAsFixed(1), expected['since_km']);
      expect(stats.buckets.map((v) => v.totals.count), expected['counts']);
      expect(find.textContaining('18 days'), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/stats-maintenance-280-${theme.name}.png'));
      await tapVisible(tester, find.text('Spending'));
      final january = find.byKey(const ValueKey('maintenance-bucket-2024-01-01'));
      await tapVisible(tester, january);
      expect(find.byKey(const ValueKey('maintenance-visit-visit5')), findsNothing);
      await tapVisible(tester, find.byKey(const ValueKey('maintenance-visit-visit1')));
      expect(find.byType(RecordSheet), findsOneWidget);
    });
  }
}
