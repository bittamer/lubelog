import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';

import 'capture_test.dart' show button, log, numberField, outlast;
import 'fuel_capture_test.dart' show field;
import 'support.dart';

Future<void> edit(WidgetTester tester) async {
  await tapVisible(tester, button('History'));
  await tapVisible(tester, find.byType(RecordRow));
  await tapVisible(tester, button('Edit record'));
}

void main() {
  for (final (type, detail) in <(String, Map<String, Object?>)>[
    (
      'note',
      {
        'tags': ['rain', 'brakes'],
        'related_id': 'server-absent',
      },
    ),
    ('expense', {'category': 'other', 'label': 'Bridge'}),
    (
      'maintenance',
      {
        'category': 'repair',
        'workshop': 'Shop',
        'tags': ['oil'],
        'items': [
          {'description': 'Part', 'amount': '8.000'},
        ],
      },
    ),
    (
      'fuel',
      {
        'unit': 'gallon',
        'volume': '2',
        'unit_price': '10',
        'calculated': 'unit_price',
        'station': 'Pump',
        'grade': '92',
        'missed': true,
        'fill': 'full',
      },
    ),
    (
      'charging',
      {
        'location': 'public',
        'energy_kwh': '5',
        'power_kw': '22',
        'current': 'dc',
        'battery_start': 0,
        'battery_end': 80,
        'duration_minutes': 15,
      },
    ),
  ]) {
    testWidgets('correct $type without losing its details or linked reading', (tester) async {
      FakeBrowser(tester);
      final record = {
        ...readingRecord('one', value: '100', vehicle: 'o'),
        'record_type': type,
        if (type != 'note') 'total_amount': '20',
        if (type != 'note') 'currency': 'IDR',
        type: detail,
        if (type == 'maintenance') 'description': 'Repair',
      };
      final server = FakeServer(signedIn: true, vehicles: [outlander], records: [record]);
      await launch(tester, server, size: const Size(360, 720));
      await edit(tester);
      await tester.enterText(field(type == 'note' ? 'Observation' : 'Note (optional)'), 'Correction');
      await tapVisible(tester, button('Save changes'));
      final updated = server.records.single;
      expect(updated['notes'], 'Correction');
      expect(updated['version'], 2);
      expect(updated['total_amount'], type == 'note' ? null : '20');
      expect(updated['reading'], containsPair('entered_value', '100'));
      expect(updated[type], detail);
    });
  }

  testWidgets('correct an unsent reading offline, then send only the correction', (tester) async {
    FakeBrowser(tester);
    final storage = FakeStorage(), server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server, storage: storage, size: const Size(320, 640), theme: ThemeMode.light);
    server.reachable = false;
    await log(tester, '100');
    await outlast(tester);
    final id = storage.rows().single['client_id'];
    await edit(tester);
    await tester.enterText(numberField, '200');
    await tapVisible(tester, button('Save changes'));
    expect(storage.rows().single['entered_value'], '200');
    expect(server.records, isEmpty);
    await tester.pumpWidget(const SizedBox());
    server.reachable = true;
    await launch(tester, server, storage: storage);
    expect(server.readings.single['client_id'], id);
    expect(server.readings.single['entered_value'], '200');
  });

  testWidgets('a concurrent deletion leaves a reviewable edit after restart, outside history totals', (tester) async {
    FakeBrowser(tester);
    final storage = FakeStorage();
    final server = FakeServer(
      signedIn: true,
      vehicles: [xsr],
      records: [readingRecord('one', value: '100')],
    );
    await launch(tester, server, storage: storage);
    await edit(tester);
    await tester.enterText(numberField, '200');
    server.records.clear();
    server.removedRecords.add('one');
    await tapVisible(tester, button('Save changes'));
    expect(storage.rows(), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await launch(tester, server, storage: storage, at: '/history');
    expect(find.byType(RecordRow), findsNothing);
    await tapVisible(tester, find.textContaining('Review my edit'));
    expect(find.textContaining('excluded from totals'), findsOneWidget);
    expect(find.textContaining('200'), findsOneWidget);
    await tapVisible(tester, button('Discard my edit'));
    expect(find.textContaining('Review my edit'), findsNothing);
  });

  testWidgets('offline and stale saves retain input, review and delete use the latest version', (tester) async {
    final browser = FakeBrowser(tester);
    final storage = FakeStorage(),
        server = FakeServer(
          signedIn: true,
          vehicles: [xsr],
          records: [readingRecord('one', value: '100')],
        );
    await launch(tester, server, storage: storage, size: const Size(360, 740));
    await edit(tester);
    await tester.enterText(numberField, '200');
    server.recordsReachable = false;
    await tapVisible(tester, button('Save changes'));
    expect(find.textContaining('Check your connection'), findsOneWidget);
    expect(storage.rows().single['entered_value'], '100');
    server.recordsReachable = true;
    server.records.single
      ..['version'] = 2
      ..['notes'] = 'Other device';
    await tapVisible(tester, button('Save changes'));
    expect(find.textContaining('saved for review'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    await browser.back();
    expect(find.text('Other device'), findsWidgets);
    await tapVisible(tester, button('Review my edit'));
    expect(find.text('200'), findsOneWidget);
    await tapVisible(tester, button('Save changes'));
    expect(server.records.single['version'], 3);
    expect(storage.rows().single['entered_value'], '200');
    await outlast(tester);
    await tapVisible(tester, button('Delete record'));
    expect(server.records, hasLength(1));
    await tapVisible(tester, button('Delete permanently'));
    expect(server.records, isEmpty);
    expect(storage.rows(), isEmpty);
  });
}
