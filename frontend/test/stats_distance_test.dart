import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/preferences.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show StatsPeriod;
import 'package:odometrix/features/history/domain/timeline.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart';

import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);

void main() {
  testWidgets('Stats shell switches tabs, persists period per account, and respects Active only', (tester) async {
    final archivedVario = {
      ...vario,
      'purchased_at': '2026-01-01',
      'sold_at': '2026-09-30',
      'archived_at': '2026-10-01T00:00:00Z',
    };
    final server = FakeServer(
      signedIn: true,
      vehicles: [avanza, xsr, archivedVario],
      records: [
        readingRecord('a1', vehicle: 'a', at: '2026-07-01T00:00:00Z', value: '45000.0'),
        readingRecord('a2', vehicle: 'a', at: '2026-10-01T00:00:00Z', value: '46500.0'),
        readingRecord('a3', vehicle: 'a', at: '2026-12-29T00:00:00Z', value: '48000.0'),
        readingRecord('x1', vehicle: 'x', at: '2026-08-01T00:00:00Z', value: '10000.0'),
        readingRecord('x2', vehicle: 'x', at: '2026-12-20T00:00:00Z', value: '11200.0'),
        readingRecord('v1', vehicle: 'v', at: '2026-07-01T00:00:00Z', value: '5000.0'),
        readingRecord('v2', vehicle: 'v', at: '2026-09-30T00:00:00Z', value: '5800.0'),
      ],
    );

    final container = await launch(tester, server, at: '/stats', now: _now);

    // Default period is Last 6 months; archived Vario's history is not loaded yet so partial history is flagged.
    expect(container.read(statsPeriodProvider), const PeriodSelection.preset(StatsPeriod.last6Months));
    expect(find.text('Last 6 months'), findsOneWidget);
    expect(find.text('Partial offline history'), findsOneWidget);

    // Load archived Vario's history onto this device, just as the archived vehicle screen does.
    final sub = container.listen(historyLoaderProvider('v'), (_, _) {});
    unawaited(container.read(historyLoaderProvider('v').notifier).load());
    await settle(tester);
    sub.close();

    // Avanza 3000 + XSR 1200 + Vario 800 = 5,000 km.
    final headline = find.byKey(const ValueKey('stats-distance-headline'));
    expect(headline, findsOneWidget);
    expect(tester.widget<Text>(headline).data, '5,000\u00a0km');
    expect(find.text('Vario 125'), findsOneWidget);
    expect(find.text('Partial offline history'), findsNothing);

    // Toggling Active only excludes archived Vario (3000 + 1200 = 4,200 km).
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    expect(tester.widget<Text>(headline).data, '4,200\u00a0km');
    expect(find.text('Vario 125'), findsNothing);

    // Switching to placeholder tabs works cleanly and returns to Distance.
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-costs')));
    expect(find.text('No recorded amounts in this period.'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
    expect(find.text('No fuel or charging records in this period'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-maintenance')));
    expect(find.textContaining('Service frequency'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-distance')));
    expect(find.byKey(const ValueKey('stats-distance-headline')), findsOneWidget);

    // Open period picker and choose "This month" (persisted to own(account, 'stats_period')).
    await tapVisible(tester, find.byKey(const ValueKey('stats-period-button')));
    await tapVisible(tester, find.text('This month'));
    expect(container.read(statsPeriodProvider), const PeriodSelection.preset(StatsPeriod.thisMonth));
    expect(page.savedPreferences[kept('stats_period')], 'this_month');
    expect(find.text('This month'), findsOneWidget);
    expect(find.textContaining('Daily usage'), findsOneWidget);

    // Reload preserves the saved period for the same account.
    final saved = {...page.savedPreferences};
    await tester.pumpWidget(const SizedBox());
    final reloaded = await launch(tester, server, at: '/stats', saved: saved, now: _now);
    expect(reloaded.read(statsPeriodProvider), const PeriodSelection.preset(StatsPeriod.thisMonth));
    expect(find.text('This month'), findsOneWidget);
  });

  testWidgets('Interactive chart tap inspects bucket and reading row drills down to RecordSheet', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [avanza],
      records: [
        readingRecord('r1', vehicle: 'a', at: '2026-07-01T00:00:00Z', value: '45000.0'),
        readingRecord('r2', vehicle: 'a', at: '2026-09-01T00:00:00Z', value: '46000.0'),
        readingRecord(
          'r3',
          vehicle: 'a',
          at: '2026-10-15T00:00:00Z',
          value: '0.0',
          change: 'replacement',
          end: '46500.0',
        ),
        readingRecord('r4', vehicle: 'a', at: '2026-11-10T00:00:00Z', value: '99999.0'), // out_of_line
        readingRecord('r5', vehicle: 'a', at: '2026-12-20T00:00:00Z', value: '800.0'),
      ],
    );

    await launch(tester, server, at: '/stats', now: _now);

    // Single vehicle mode hides Active only toggle.
    expect(find.byKey(const ValueKey('stats-active-only-toggle')), findsNothing);
    // Total: 1000 + 500 + 800 = 2,300 km.
    expect(find.text('2,300\u00a0km'), findsOneWidget);

    // Tapping the first bar on the chart changes the readout from December to July.
    final canvas = find.byKey(const ValueKey('distance-chart-canvas'));
    expect(canvas, findsOneWidget);
    final rect = tester.getRect(canvas);
    await tester.tapAt(Offset(rect.left + 8, rect.center.dy));
    await tester.pump();
    expect(find.textContaining('July 2026'), findsOneWidget);

    // Meter history shows flagged out-of-line warning and replacement note.
    expect(find.textContaining('Odometer replaced'), findsOneWidget);
    expect(find.textContaining('isn’t counted'), findsOneWidget);

    // Tapping a reading row drills down directly to the source RecordSheet.
    await tapVisible(tester, find.byKey(const ValueKey('stats-reading-r5')));
    expect(find.byType(RecordSheet), findsOneWidget);
    expect(find.text('800\u00a0km'), findsWidgets);
  });

  testWidgets('Sparse single reading never shows zero and incomplete offline history is flagged', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [avanza],
      records: [readingRecord('only-one', vehicle: 'a', at: '2026-12-10T08:00:00Z', value: '12345.0')],
    );

    await launch(tester, server, at: '/stats', now: _now);
    expect(find.text('Need another reading'), findsOneWidget);
    expect(find.byKey(const ValueKey('stats-distance-headline')), findsNothing);
    expect(find.byKey(const ValueKey('stats-reading-only-one')), findsOneWidget);

    // With an unexplained drop, period distance shows "At least ...".
    final dropServer = FakeServer(
      signedIn: true,
      vehicles: [avanza],
      records: [
        readingRecord('d1', vehicle: 'a', at: '2026-08-01T00:00:00Z', value: '48000.0'),
        readingRecord('d2', vehicle: 'a', at: '2026-09-01T00:00:00Z', value: '48400.0'),
        readingRecord('d3', vehicle: 'a', at: '2026-10-01T00:00:00Z', value: '10.0'),
        readingRecord('d4', vehicle: 'a', at: '2026-11-01T00:00:00Z', value: '310.0'),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    await launch(tester, dropServer, at: '/stats', now: _now);
    expect(find.text('At least 700\u00a0km'), findsOneWidget);
    expect(find.text('At least · meter gap in period'), findsOneWidget);
  });

  testWidgets('Incomplete offline history indicator appears when archived history is missing', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [avanza, xsr, vario],
      records: [
        readingRecord('a1', vehicle: 'a', at: '2026-08-01T00:00:00Z', value: '1000.0'),
        readingRecord('a2', vehicle: 'a', at: '2026-12-20T00:00:00Z', value: '1500.0'),
        // Vario is archived, so initial sync skips its records while history summary reports a gap.
        readingRecord('v1', vehicle: 'v', at: '2026-09-01T00:00:00Z', value: '2000.0'),
      ],
    );

    await launch(tester, server, at: '/stats', now: _now);
    expect(find.text('Partial offline history'), findsOneWidget);
    expect(find.textContaining('Offline history on this device is incomplete'), findsOneWidget);

    // Turning Active only on clears the archived-history warning.
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    expect(find.text('Partial offline history'), findsNothing);
  });
}
