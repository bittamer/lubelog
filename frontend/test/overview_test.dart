import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/dashboard/presentation/dashboard.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart';

import 'dashboard_test.dart' show now, rich, visit;
import 'support.dart';

FakeServer fleet() => FakeServer(
  signedIn: true,
  vehicles: [avanza, xsr, vario],
  records: [
    ...rich().records,
    {...visit('sold', 12, amount: '75000'), 'vehicle_id': 'v'},
    {...visit('too-late', 11, amount: '900000'), 'occurred_at': local(11, 30, 10, 0)},
  ],
);

void main() {
  test('previous dates stop at the same day or the end of a shorter month', () {
    expect(previousElapsedMonth(const CalendarDate(2026, 1, 1)).toString(), '2025-12-01..2025-12-01');
    expect(previousElapsedMonth(const CalendarDate(2024, 3, 31)).toString(), '2024-02-01..2024-02-29');
  });
  testWidgets('full ownership coverage includes archived distance and cost per km', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [
        avanza,
        xsr,
        {...vario, 'sold_at': '2026-12-20'},
      ],
      records: [
        for (final id in ['a', 'x', 'v']) ...[
          readingRecord('start-$id', vehicle: id, at: local(12, 1, 0, 0), value: '100'),
          readingRecord('end-$id', vehicle: id, at: local(12, id == 'v' ? 21 : 30, 0, 0), value: '200'),
        ],
        {...visit('sold', 12, amount: '75000'), 'vehicle_id': 'v'},
        {...visit('outside', 12, amount: '900000'), 'vehicle_id': 'v', 'occurred_at': local(12, 25, 10, 0)},
      ],
    );
    await launch(tester, server, at: '/stats', now: now);
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    await tapVisible(tester, find.text('Home'));
    await settle(tester);
    expect(find.text('Recorded cost/km'), findsOneWidget);
    expect(find.text('Rp\u00a0250/km'), findsOneWidget);
    await tapVisible(tester, find.text('Distance'));
    expect(find.byKey(const ValueKey('stats-distance-headline')), findsOneWidget);
    expect(find.textContaining('300'), findsWidgets);
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    for (final sparse in [true, false]) {
      final name = 'overview-${sparse ? 'sparse' : 'rich'}-280-${theme.name}';
      testWidgets(name, (tester) async {
        await launch(
          tester,
          sparse ? FakeServer(signedIn: true, vehicles: [avanza, xsr], records: [visit('service', 12)]) : fleet(),
          now: now,
          theme: theme,
          size: const Size(280, 1380),
          reducedMotion: true,
        );
        expect(find.byType(DashboardDial), findsOneWidget);
        expect(find.text('Calendar progress · 29/31'), findsOneWidget);
        expect(find.text('Recent activity'), findsOneWidget);
        expect(find.text('No recorded amounts in this period.'), sparse ? findsOneWidget : findsNothing);
        expect(find.textContaining('+Rp\u00a050,000'), sparse ? findsNothing : findsOneWidget);
        expect(find.textContaining('Partial offline history'), findsNothing);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
      });
    }
  }
  testWidgets('Overview ignores Active only, then opens matching Costs and returns to the garage', (tester) async {
    final browser = FakeBrowser(tester);
    await launch(tester, fleet(), at: '/stats', now: now, saved: {kept('stats_period'): 'last_month'});
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    await tapVisible(tester, find.text('Home'));
    await settle(tester);
    expect(find.text('Rp\u00a0300,000'), findsWidgets);
    await tapVisible(tester, find.text('Recorded spending'));
    expect(tester.widget<Text>(find.byKey(const ValueKey('spend-total'))).data, 'Rp\u00a0300,000');
    expect(page.savedPreferences[kept('stats_period')], 'last_month');
    await browser.back();
    expect(browser.address, '/');
    await tapVisible(tester, find.text('December 2026'));
    await tapVisible(tester, find.byKey(const ValueKey('sold')).first);
    expect(find.byType(RecordSheet), findsOneWidget);
  });
  testWidgets('unverified archive keeps cached amounts but suppresses comparisons', (tester) async {
    final storage = FakeStorage();
    final server = fleet();
    await launch(tester, server, now: now, storage: storage);
    await tester.pumpWidget(const SizedBox());
    server.recordsReachable = false;
    await launch(tester, server, now: now, storage: storage, size: const Size(280, 740), textScale: 1.5);
    expect(find.textContaining('Archived history unverified · Vario 125'), findsOneWidget);
    expect(find.text('Rp\u00a0300,000'), findsWidgets);
    expect(find.textContaining('+Rp'), findsNothing);
    expect(find.text('Recorded cost/km'), findsNothing);
  });
}
