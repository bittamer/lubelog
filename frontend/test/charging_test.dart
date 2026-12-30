import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/features/capture/domain/charging.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';

import 'support.dart';

Finder button(String label) => find.widgetWithText(TextButton, label);
Finder field(String label) =>
    find.descendant(of: find.widgetWithText(LabelledField, label), matching: find.byType(TextField));

void main() {
  testWidgets('restart restores a charging draft, Repeat keeps only the tariff and charger choices', (tester) async {
    final storage = FakeStorage(), server = FakeServer(signedIn: true, vehicles: [ioniq]);
    final first = await launch(tester, server, at: '/charging', storage: storage);
    await tester.enterText(field('Energy delivered (kWh)'), '5.01');
    await tester.enterText(field('Tariff per kWh (IDR)'), '123');
    await tester.enterText(field('Power (kW)'), '22');
    await tapVisible(tester, button('DC'));
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    await launch(tester, server, at: '/charging', storage: storage);
    expect(find.text('22'), findsOneWidget);
    await tapVisible(tester, button('Save charging session'));
    expect(server.records.single['charging'], containsPair('current', 'dc'));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow));
    await tapVisible(tester, button('Repeat'));
    expect(tester.widget<TextField>(field('Tariff per kWh (IDR)')).controller!.text, '123');
    expect(tester.widget<TextField>(field('Energy delivered (kWh)')).controller!.text, isEmpty);
    expect(tester.widget<TextField>(field('Power (kW)')).controller!.text, isEmpty);
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('charging at phone width, ${theme.name}', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [ioniq]),
        at: '/charging',
        size: const Size(360, 800),
        theme: theme,
        now: DateTime(2026, 12, 29, 18, 40),
      );
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/charging-${theme.name}.png'));
    });
  }

  testWidgets('a failed write preserves the draft and an earlier tariff is reusable offline', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [ioniq]), storage = FakeStorage();
    await launch(tester, server, storage: storage, at: '/charging', size: const Size(320, 720), reducedMotion: true);
    server.reachable = false;
    storage.full = true;
    await tester.enterText(field('Energy delivered (kWh)'), '2');
    await tester.enterText(field('Tariff per kWh (IDR)'), '0.125');
    await tapVisible(tester, button('Save charging session'));
    expect(find.textContaining('Not saved.'), findsOneWidget);
    expect(storage.rows(), isEmpty);
    storage.full = false;
    await tapVisible(tester, button('Save charging session'));
    expect(storage.rows().single['total_amount'], '0.25');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tapVisible(tester, button('Add').last);
    await tapVisible(tester, button('Charging'));
    await tester.enterText(field('Energy delivered (kWh)'), '3');
    await tapVisible(tester, find.textContaining('Reuse tariff'));
    expect(find.textContaining('Calculated total · 0.375 IDR'), findsOneWidget);
    await tapVisible(tester, button('Save charging session'));
    expect(storage.rows().map((row) => row['total_amount']), unorderedEquals(['0.25', '0.375']));
  });

  testWidgets('a cached Indonesian session keeps sparse values distinct at phone width', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [ioniq]), storage = FakeStorage();
    await launch(
      tester,
      server,
      storage: storage,
      at: '/charging',
      size: const Size(320, 700),
      saved: {'language': 'id'},
      theme: ThemeMode.light,
    );
    await tapVisible(tester, button('Umum'));
    await tester.enterText(field('Energi yang diterima (kWh)'), '12,75');
    await tester.enterText(field('Baterai awal (%)'), '0');
    await tester.enterText(field('Baterai akhir (%)'), '101');
    await tapVisible(tester, button('Simpan pengisian daya'));
    expect(find.textContaining('Periksa nilai'), findsOneWidget);
    expect(storage.rows(), isEmpty);
    await tester.enterText(field('Baterai akhir (%)'), '90');
    await tester.enterText(field('Durasi (menit)'), '75');
    await tapVisible(tester, button('DC'));
    await tapVisible(tester, button('Simpan pengisian daya'));
    expect(server.records.single['charging'], {
      'location': 'public',
      'energy_kwh': '12.75',
      'battery_start': 0,
      'battery_end': 90,
      'duration_minutes': 75,
      'current': 'dc',
    });
    expect(storage.rows().single['total_amount'], isNull);
  });

  test('a tariff rounds only the final amount', () {
    final examples = jsonDecode(File('../fixtures/calculations/charging.json').readAsStringSync()) as List<Object?>;
    for (final example in examples.cast<Map<String, Object?>>()) {
      expect(
        chargingCost(
          Decimal.parse(example['energy']! as String),
          Decimal.parse(example['tariff']! as String),
        ).toStringAsFixed(3),
        example['total'],
      );
    }
  });

  testWidgets('PHEV charging survives offline restart and keeps power separate from energy', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [outlander]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    await tapVisible(tester, button('Add').last);
    expect(find.text('Fuel'), findsOneWidget);
    await tapVisible(tester, button('Charging'));
    server.reachable = false;
    await tester.enterText(field('Energy delivered (kWh)'), '18.5');
    await tester.enterText(field('Tariff per kWh (IDR)'), '1500');
    await tester.enterText(field('Power (kW)'), '7.4');
    await tester.enterText(field('Odometer (optional) (km)'), '999');
    await tapVisible(tester, button('AC'));
    await tapVisible(tester, button('Save charging session'));
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(storage.rows().single['total_amount'], '27750');
    await tester.pumpWidget(const SizedBox());
    server.reachable = true;
    await launch(tester, server, storage: storage);
    final saved = server.records.single;
    expect(saved['charging'], {
      'energy_kwh': '18.5',
      'tariff_per_kwh': '1500',
      'power_kw': '7.4',
      'location': 'home',
      'current': 'ac',
    });
    expect(saved['reading'], containsPair('entered_value', '999'));
    expect(storage.rows().single['sync_status'], 'synced');
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow));
    expect(find.textContaining('7.4 kW'), findsOneWidget);
  });

  testWidgets('power alone cannot save, explicit free survives retry without power', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [ioniq]), storage = FakeStorage();
    await launch(tester, server, storage: storage, at: '/history/charging');
    await tester.enterText(field('Power (kW)'), '7');
    await tapVisible(tester, button('Save charging session'));
    expect(find.textContaining('Enter energy or'), findsOneWidget);
    expect(storage.rows(), isEmpty);
    await tester.enterText(field('Power (kW)'), '');
    await tester.enterText(field('Total cost (IDR)'), '0');
    server.lostAnswers.add('POST charging');
    await tapVisible(tester, button('Save charging session'));
    expect(server.records.single['total_amount'], '0');
    expect(server.records.single['charging'], {'location': 'home'});
    await tester.pumpWidget(const SizedBox());
    await launch(tester, server, storage: storage);
    expect(server.records, hasLength(1));
    expect(storage.rows().single['sync_status'], 'synced');
  });
}
