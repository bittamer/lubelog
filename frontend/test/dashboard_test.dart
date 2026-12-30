import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/dashboard/presentation/dashboard.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';

import 'support.dart';

final now = DateTime(2026, 12, 29, 14, 5);

Map<String, Object?> visit(String id, int month, {String? amount}) => {
  ...readingRecord(id, at: local(month, 12, 10, 0)),
  'record_type': 'maintenance',
  'description': 'Oil change',
  'reading': null,
  'currency': 'IDR',
  'total_amount': amount,
  'maintenance': {'category': 'service', 'workshop': '', 'tags': <String>[], 'items': <Object>[]},
};

Map<String, Object?> fill(String id, int day, String km) => {
  ...readingRecord(id, at: local(12, day, 0, 0), value: km),
  'record_type': 'fuel',
  'currency': 'IDR',
  'total_amount': '50000',
  'fuel': {
    'unit': 'litre',
    'volume': '4',
    'unit_price': '12500',
    'grade': 'RON 92',
    'fill': 'full',
    'calculated': 'total',
  },
};

FakeServer rich() => FakeServer(
  signedIn: true,
  vehicles: [xsr],
  records: [
    visit('previous', 11, amount: '250000'),
    fill('open', 1, '18000'),
    visit('oil', 12, amount: '125000'),
    fill('close', 20, '18200'),
    readingRecord('end', at: local(12, 30, 0, 0), value: '18300'),
  ],
);

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    for (final sparse in [true, false]) {
      final name = 'dashboard-${sparse ? 'service' : 'rich'}-280-${theme.name}';
      testWidgets(name, (tester) async {
        final server = sparse ? FakeServer(signedIn: true, vehicles: [xsr], records: [visit('service', 12)]) : rich();
        await launch(tester, server, now: now, theme: theme, size: const Size(280, 1150), reducedMotion: true);
        expect(find.text('Nothing logged yet'), findsNothing);
        expect(find.text('Recent activity'), findsOneWidget);
        expect(find.byType(DashboardDial), sparse ? findsNothing : findsOneWidget);
        expect(find.text('Recorded spending'), sparse ? findsNothing : findsOneWidget);
        expect(find.text('Monthly spending'), sparse ? findsNothing : findsOneWidget);
        expect(find.text('Fuel efficiency'), sparse ? findsNothing : findsOneWidget);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
        if (sparse) {
          await tapVisible(tester, find.byKey(const ValueKey('service')));
        } else {
          await tapVisible(tester, find.text('November 2026'));
          await tapVisible(tester, find.byKey(const ValueKey('previous')));
        }
        expect(find.byType(RecordSheet), findsOneWidget);
      });
    }
  }
  testWidgets('Home inspects this month without replacing the saved Stats period', (tester) async {
    await launch(tester, rich(), now: now, saved: {kept('stats_period'): 'last_month'});
    expect(find.text('Rp\u00a0225,000'), findsWidgets);
    expect(find.text('Recorded cost/km'), findsOneWidget);
    await tapVisible(tester, find.text('Recorded spending'));
    expect(find.text('This month'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('spend-total'))).data, 'Rp\u00a0225,000');
    expect(page.savedPreferences[kept('stats_period')], 'last_month');
  });
  testWidgets('incomplete distance suppresses rates and metric visibility belongs to this account', (tester) async {
    final server = rich()..records.removeLast();
    await launch(tester, server, now: now);
    expect(find.text('Recorded cost/km'), findsNothing);
    await tapVisible(tester, find.text('Home metrics'));
    await tapVisible(tester, find.widgetWithText(TickRow, 'Recorded spending'));
    expect(page.savedPreferences[kept('dashboard_metrics')], 'spending');
    await tapVisible(tester, find.text('Home metrics'));
    expect(find.text('Recorded spending'), findsNothing);
  });

  testWidgets('Distance opens this month and browser Back returns to Home', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, rich(), now: now, size: const Size(280, 720), textScale: 1.5, saved: {kept('distance'): 'mi'});
    expect(find.text('Recorded cost/mi'), findsOneWidget);
    await tapVisible(tester, find.byType(DashboardDial));
    expect(browser.address, '/stats');
    expect(find.byKey(const ValueKey('stats-distance-headline')), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('stats-reading-close')));
    expect(find.byType(RecordSheet), findsOneWidget);
    await browser.back();
    expect(browser.address, '/stats');
    await browser.back();
    expect(browser.address, '/');
    expect(find.byType(DashboardDial), findsOneWidget);
  });

  testWidgets('Free charging stays zero and efficiency opens the saved session', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [ioniq],
      records: [
        readingRecord('first', vehicle: 'i', at: local(12, 1, 0, 0), value: '500'),
        readingRecord('last', vehicle: 'i', at: local(12, 20, 0, 0), value: '600'),
        {
          ...readingRecord('free', vehicle: 'i', at: local(12, 12, 10, 0)),
          'reading': null,
          'record_type': 'charging',
          'total_amount': '0',
          'currency': 'IDR',
          'charging': {'location': 'home', 'energy_kwh': '20'},
        },
      ],
    );
    await launch(tester, server, now: now);
    expect(find.text('Rp\u00a00'), findsOneWidget);
    expect(find.textContaining('km/kWh'), findsOneWidget);
    expect(find.text('Fuel efficiency'), findsNothing);
    await tapVisible(tester, find.text('Charging efficiency'));
    await tapVisible(tester, find.byKey(const ValueKey('charging-sources-i')));
    await tapVisible(tester, find.byKey(const ValueKey('charging-source-free')));
    expect(find.byType(RecordSheet), findsOneWidget);
  });

  testWidgets('An offline reading updates Home and keeps the original record accessible', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [xsr],
      records: [readingRecord('first', at: local(12, 2, 10, 0), value: '18100')],
    );
    final storage = FakeStorage();
    final first = await launch(tester, server, now: now, storage: storage);
    expect(find.textContaining('Add a new odometer reading'), findsOneWidget);
    expect(find.byType(DashboardDial), findsNothing);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    await saveOffline(storage, '18200');
    server.recordsReachable = false;
    await launch(tester, server, now: now, storage: storage);
    expect(find.text('Includes changes waiting to sync.'), findsOneWidget);
    expect(find.descendant(of: find.byType(DashboardDial), matching: find.textContaining('100')), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('mine')));
    expect(find.byType(RecordSheet), findsOneWidget);
  });
}
