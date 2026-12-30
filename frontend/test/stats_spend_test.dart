import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';
import 'package:odometrix/features/vehicles/domain/vehicles.dart';

import 'support.dart';

final now = DateTime(2026, 12, 29, 14, 5);
Map<String, Object?> payment(String id, String vehicle, String amount, int month) => {
  ...readingRecord(id, vehicle: vehicle, at: local(month, 12, 10, 0)),
  'record_type': 'expense',
  'reading': null,
  'currency': 'IDR',
  'total_amount': amount,
  'expense': {'category': 'parking', 'label': 'Market'},
};

FakeServer garage() => FakeServer(
  signedIn: true,
  vehicles: [
    avanza,
    xsr,
    {...vario, 'sold_at': '2026-09-30'},
  ],
  records: [
    payment('p', 'a', '50000', 12),
    payment('old', 'v', '500000', 9),
    payment('late', 'v', '999999', 10),
    {
      ...readingRecord('f', vehicle: 'a', at: local(10, 12, 10, 0)),
      'record_type': 'fuel',
      'total_amount': '300000',
      'currency': 'IDR',
      'reading': null,
      'fuel': {
        'unit': 'litre',
        'volume': null,
        'unit_price': null,
        'grade': '',
        'station': '',
        'fill': 'unknown',
        'missed': false,
        'calculated': 'none',
      },
    },
    {
      ...readingRecord('m', vehicle: 'x', at: local(11, 12, 10, 0)),
      'record_type': 'maintenance',
      'description': 'Oil change',
      'total_amount': '150000',
      'currency': 'IDR',
      'reading': null,
      'maintenance': {
        'category': 'service',
        'workshop': '',
        'tags': <String>[],
        'items': [
          {'description': 'Oil', 'amount': '120000'},
        ],
      },
    },
  ],
);

Future<void> costs(WidgetTester tester) async {
  await tapVisible(tester, find.byKey(const ValueKey('stats-tab-costs')));
  await settle(tester);
}

String? amount(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('spend-total'))).data;

void main() {
  testWidgets('historical totals refresh, clip ownership and drill into a saved payment', (tester) async {
    final server = garage();
    var clock = now;
    final container = await launch(tester, server, at: '/stats', clock: () => clock);
    await costs(tester);
    expect(amount(tester), 'Rp\u00a01,000,000');
    expect(find.textContaining('Archived history unverified'), findsNothing);
    expect(find.text('Rp\u00a0450,000'), findsOneWidget);
    expect(find.textContaining('/km'), findsNothing);
    expect(find.textContaining('September 2026'), findsOneWidget);
    server.records[1] = {...server.records[1], 'version': 2, 'total_amount': '250000'};
    clock = clock.add(const Duration(seconds: 5));
    unawaited(container.read(syncProvider(container.read(accountIdProvider)!).notifier).sync());
    await settleUntil(tester, () => amount(tester) == 'Rp\u00a0750,000');
    expect(amount(tester), 'Rp\u00a0750,000');
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    expect(amount(tester), 'Rp\u00a0500,000');
    await tapVisible(tester, find.text('Parking'));
    await tapVisible(tester, find.byKey(const ValueKey('p')));
    expect(find.byType(RecordSheet), findsOneWidget);
  });

  testWidgets('unreachable archive names the gap beside the partial subtotal', (tester) async {
    final server = garage();
    await launch(tester, server, at: '/stats', now: now);
    server.recordsReachable = false;
    await costs(tester);
    expect(amount(tester), 'Rp\u00a0500,000');
    expect(find.textContaining('Archived history unverified · Vario 125'), findsOneWidget);
    expect(find.textContaining('Last synced'), findsOneWidget);
  });

  for (final complete in [true, false]) {
    testWidgets('rates require exact period boundaries, full coverage $complete', (tester) async {
      final records = garage().records;
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza],
        records: [
          readingRecord('start', vehicle: 'a', at: local(11, 1, 0, 0), value: '12000'),
          readingRecord('end', vehicle: 'a', at: complete ? local(12, 1, 0, 0) : local(11, 30, 23, 59), value: '13000'),
          {...records[3], 'occurred_at': local(11, 2, 9, 0)},
          {...records[4], 'vehicle_id': 'a'},
          payment('tax', 'a', '500000', 11),
          payment('lot', 'a', '50000', 11),
          payment('outside', 'a', '999999', 12),
        ],
      );
      await launch(tester, server, at: '/stats', now: now, saved: {kept('stats_period'): 'last_month'});
      await costs(tester);
      expect(amount(tester), 'Rp\u00a01,000,000');
      for (final rate in ['300', '450', '1,000']) {
        expect(find.text('Rp\u00a0$rate/km'), complete ? findsOneWidget : findsNothing);
      }
    });
  }

  testWidgets('offline restart keeps the archived payments but marks refresh unavailable', (tester) async {
    final storage = FakeStorage();
    final server = garage();
    await launch(tester, server, at: '/stats', now: now, storage: storage);
    await costs(tester);
    expect(amount(tester), 'Rp\u00a01,000,000');
    await tester.pumpWidget(const SizedBox());
    server.recordsReachable = false;
    await launch(tester, server, at: '/stats', now: now, storage: storage);
    await costs(tester);
    expect(amount(tester), 'Rp\u00a01,000,000');
    expect(find.textContaining('Archived history unverified'), findsOneWidget);
    expect(find.textContaining('Last synced'), findsOneWidget);
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    for (final width in [280, 412]) {
      testWidgets('spend $width ${theme.name}', (tester) async {
        await launch(
          tester,
          garage(),
          at: '/stats',
          now: now,
          size: Size(width.toDouble(), 1280),
          saved: {'theme': theme.name, 'language': width == 280 ? 'id' : 'en'},
        );
        await costs(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/stats-spend-$width-${theme.name}.png'));
      });
    }
  }
}
