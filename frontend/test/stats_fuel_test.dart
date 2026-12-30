import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';

import 'support.dart';

Map<String, Object?> fill(
  String id,
  String date,
  String? km,
  String litres, {
  String price = '10',
  String grade = 'RON 92',
}) => {
  ...readingRecord(id, at: '${date}T08:00:00Z', value: km ?? '0'),
  'record_type': 'fuel',
  if (km == null) 'reading': null,
  'fuel': {
    'unit': 'litre',
    'volume': litres,
    'unit_price': price,
    'grade': grade,
    'fill': km == null ? 'partial' : 'full',
    'calculated': 'total',
  },
  'currency': 'IDR',
  'total_amount': '${int.parse(litres) * int.parse(price)}',
};

void main() {
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('Indonesian fuel stats, ${theme.name}', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [xsr],
        records: [
          fill('a', '2026-12-01', '100', '4', price: '12500'),
          fill('b', '2026-12-04', '280', '4', price: '12500'),
        ],
      );
      await launch(
        tester,
        server,
        at: '/stats',
        now: DateTime(2026, 12, 12),
        size: const Size(320, 900),
        saved: {'language': 'id', 'theme': theme.name},
      );
      await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/stats-fuel-id-${theme.name}.png'));
    });
    testWidgets('Fuel results open contributing purchases on a narrow phone in $theme', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [xsr],
        records: [
          fill('a', '2026-11-28', '100', '30', grade: 'Other'),
          fill('b', '2026-12-02', null, '3'),
          fill('c', '2026-12-05', '220', '7', price: '20'),
        ],
      );
      await launch(
        tester,
        server,
        at: '/stats',
        now: DateTime(2026, 12, 12),
        size: const Size(280, 740),
        theme: theme,
        textScale: 1.2,
        reducedMotion: true,
      );
      await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
      await tapVisible(tester, find.byKey(const ValueKey('stats-period-button')));
      await tapVisible(tester, find.text('This month'));
      expect(find.text('Other'), findsNothing);
      expect(find.text('12.0\u00a0km/L'), findsOneWidget);
      await tapVisible(tester, find.text('Rp\u00a017/L'));
      expect(find.textContaining('Price · RON 92'), findsNWidgets(2));
      await tapVisible(tester, find.text('12.0\u00a0km/L'));
      expect(find.textContaining('Opening tank'), findsOneWidget);
      expect(find.textContaining('Closing tank'), findsOneWidget);
      await tapVisible(tester, find.textContaining('Partial · RON 92'));
      expect(find.byType(RecordSheet), findsOneWidget);
    });
  }
  testWidgets('One priced fill still shows its price without an economy estimate', (tester) async {
    await launch(
      tester,
      FakeServer(signedIn: true, vehicles: [xsr], records: [fill('a', '2026-12-01', '100', '4')]),
      at: '/stats',
      now: DateTime(2026, 12, 12),
    );
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
    expect(find.textContaining('km/L'), findsNothing);
    expect(find.text('Rp\u00a010/L'), findsOneWidget);
  });
}
