import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/history/presentation/record_sheet.dart';

import 'support.dart';

Map<String, Object?> _purchase(
  String id,
  String vehicle,
  String cost, {
  bool fuel = false,
  String at = '2026-11-12T01:00:00Z',
}) => {
  ...readingRecord(id, vehicle: vehicle, at: at),
  'reading': null,
  'record_type': fuel ? 'fuel' : 'charging',
  'total_amount': cost,
  'currency': 'IDR',
  if (fuel) 'fuel': {'unit': 'gallon', 'volume': '1'} else 'charging': {'location': 'home', 'energy_kwh': '20'},
};

void main() {
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('Energy comparison, sources and period at phone width ${theme.name}', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [outlander, ioniq],
        records: [
          for (final id in ['o', 'i']) ...[
            readingRecord('start$id', vehicle: id, at: '2026-11-01T00:00:00Z', value: '500'),
            readingRecord('end$id', vehicle: id, at: '2026-11-30T00:00:00Z', value: '600'),
          ],
          _purchase('free', 'i', '0'),
          _purchase('paid', 'o', '25000'),
          _purchase('tank', 'o', '50000', fuel: true),
        ],
      );
      await launch(tester, server, at: '/stats', theme: theme, size: const Size(360, 820), now: DateTime(2026, 12, 29));
      await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
      expect(find.textContaining('750/km'), findsOneWidget);
      expect(find.textContaining('0/km'), findsNWidgets(2));
      expect(find.textContaining('3.79\u00a0L'), findsOneWidget);
      expect(find.textContaining('km/kWh'), findsOneWidget);
      expect(find.textContaining('20\u00a0kWh'), findsNWidgets(2));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/stats-charging-${theme.name}.png'));
      await tapVisible(tester, find.byKey(const ValueKey('stats-period-button')));
      await tapVisible(tester, find.text('This month'));
      expect(find.textContaining('No fuel or charging'), findsOneWidget);
      await tapVisible(tester, find.byKey(const ValueKey('stats-period-button')));
      await tapVisible(tester, find.text('Last month'));
      await tapVisible(tester, find.byKey(const ValueKey('charging-sources-o')));
      await tapVisible(tester, find.byKey(const ValueKey('charging-source-paid')));
      expect(find.byType(RecordSheet), findsOneWidget);
    });
  }
  testWidgets('A session after coverage keeps energy and cost but no rate', (tester) async {
    await launch(
      tester,
      FakeServer(
        signedIn: true,
        vehicles: [ioniq],
        records: [
          readingRecord('first', vehicle: 'i', at: '2026-11-01T00:00:00Z', value: '500'),
          readingRecord('last', vehicle: 'i', at: '2026-11-12T00:00:00Z', value: '600'),
          _purchase('late', 'i', '12000'),
        ],
      ),
      size: const Size(280, 720),
      at: '/stats',
      now: DateTime(2026, 12, 29),
    );
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
    expect(find.textContaining('Partial coverage'), findsOneWidget);
    expect(find.textContaining('20\u00a0kWh'), findsOneWidget);
    expect(find.textContaining('/km'), findsNothing);
    expect(find.textContaining('km/kWh'), findsNothing);
  });

  testWidgets('Partial offline scope suppresses rates until Active only removes the gap', (tester) async {
    await launch(
      tester,
      FakeServer(
        signedIn: true,
        vehicles: [ioniq, avanza, vario],
        records: [
          readingRecord('first', vehicle: 'i', at: '2026-11-01T00:00:00Z', value: '500'),
          readingRecord('last', vehicle: 'i', at: '2026-11-30T00:00:00Z', value: '600'),
          _purchase('free', 'i', '0'),
          _purchase('unloaded', 'v', '12000', fuel: true),
        ],
      ),
      size: const Size(280, 740),
      device: const [Locale('id')],
      at: '/stats',
      now: DateTime(2026, 12, 29),
    );
    await tapVisible(tester, find.byKey(const ValueKey('stats-tab-energy')));
    expect(find.textContaining('Cakupan sebagian'), findsOneWidget);
    expect(find.textContaining('/km'), findsNothing);
    await tapVisible(tester, find.byKey(const ValueKey('stats-active-only-toggle')));
    expect(find.textContaining('Cakupan sebagian'), findsNothing);
    expect(find.textContaining('0/km'), findsOneWidget);
  });
}
