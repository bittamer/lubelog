import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';

import 'support.dart';

Finder button(String label) => find.widgetWithText(TextButton, label);
Finder field(String label) => find.descendant(
  of: find.byWidgetPredicate((widget) => widget is LabelledField && widget.label == label),
  matching: find.byType(TextField),
);

Future<void> openFuel(WidgetTester tester) async {
  await tapVisible(tester, button('Add').last);
  await tapVisible(tester, button('Fuel'));
  expect(find.text('Log fuel'), findsOneWidget);
}

void main() {
  testWidgets('failed storage keeps a partial fill with one reading, then saves it once offline', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage, size: const Size(320, 700));
    server.reachable = false;
    await openFuel(tester);
    await tapVisible(tester, button('Save fuel'));
    expect(find.text('Enter a volume or total.'), findsOneWidget);
    await tester.enterText(field('Volume (L)'), '2.125');
    await tester.enterText(field('Price / L'), '12345.6789');
    await settle(tester);
    expect(find.textContaining('26,234.568'), findsOneWidget);
    await tester.enterText(field('Fuel grade'), 'RON 92');
    await tester.enterText(field('Odometer (optional) (km)'), '150');
    await tapVisible(tester, find.text('Partial'));
    await tapVisible(tester, find.text('Missed a previous fill-up'));
    await tester.enterText(field('Station'), 'Bandung');
    storage.full = true;
    await tapVisible(tester, button('Save fuel'));
    expect(find.textContaining('Not saved.'), findsOneWidget);
    expect(storage.rows(), isEmpty);
    storage.full = false;
    await tapVisible(tester, button('Save fuel'));
    final row = storage.rows().single;
    expect(row['total_amount'], '26234.568');
    expect(row['entered_value'], '150');
    final fuel = jsonDecode(row['fuel_json'] as String);
    expect(fuel, containsPair('station', 'Bandung'));
    expect(fuel, containsPair('fill', 'partial'));
    expect(fuel, containsPair('missed', true));
    expect(fuel, containsPair('calculated', 'total'));
    await tapVisible(tester, button('History'));
    expect(find.byType(RecordRow), findsOneWidget);
    expect(find.textContaining('26,234.568'), findsOneWidget);
    await tapVisible(tester, find.byType(RecordRow));
    expect(find.textContaining('Bandung'), findsOneWidget);
  });

  testWidgets('recent grade is remembered but station and price need confirmation', (tester) async {
    final old = readingRecord('old')
      ..addAll({
        'record_type': 'fuel',
        'reading': null,
        'total_amount': '20.000',
        'currency': 'IDR',
        'fuel': {
          'unit': 'litre',
          'grade': 'Premium',
          'station': 'North',
          'volume': '2.000000',
          'unit_price': '10.000000',
          'calculated': 'none',
          'fill': 'full',
          'missed': true,
        },
      });
    final server = FakeServer(signedIn: true, vehicles: [xsr], records: [old]), storage = FakeStorage();
    await launch(tester, server, storage: storage, theme: ThemeMode.light, size: const Size(360, 740));
    server.reachable = false;
    await openFuel(tester);
    expect(tester.widget<TextField>(field('Fuel grade')).controller!.text, 'Premium');
    expect(find.textContaining('Use previous price'), findsOneWidget);
    expect(find.text('North'), findsOneWidget);
    await tester.enterText(field('Volume (L)'), '5');
    await tapVisible(tester, button('Save fuel'));
    final row = storage.rows().singleWhere((row) => row['sync_status'] == 'pending');
    expect(row['total_amount'], isNull);
    expect(row['entered_value'], isNull);
    final fuel = jsonDecode(row['fuel_json'] as String);
    expect(fuel, containsPair('fill', 'unknown'));
    expect(fuel, containsPair('missed', false));
    expect(fuel, containsPair('station', ''));
    expect(fuel, isNot(contains('unit_price')));

    await openFuel(tester);
    await tapVisible(tester, find.textContaining('Use previous price'));
    await tapVisible(tester, find.text('North'));
    await tester.enterText(field('Volume (L)'), '1.5');
    await settle(tester);
    expect(find.textContaining('Calculated · Total · IDR 15'), findsOneWidget);
    await tester.enterText(field('Fuel grade'), 'Special');
    await tapVisible(tester, button('Save fuel'));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.text('Special'));
    expect(find.byType(RecordRow), findsOneWidget);
    expect(find.textContaining('Special · IDR 15'), findsOneWidget);
    await tapVisible(tester, find.byType(RecordRow));
    expect(find.textContaining('North'), findsOneWidget);
  });
}
