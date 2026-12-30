import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_test.dart' show log, wheels, indicator, outlast;
import 'expense_test.dart' show openExpense, field, button;
import 'fuel_capture_test.dart' as capture show field;
import 'support.dart';

void main() {
  for (final offline in [true, false]) {
    testWidgets('Undo restores the previous dashboard and pending count (offline $offline)', (tester) async {
      FakeBrowser(tester);
      final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
      await launch(
        tester,
        server,
        storage: storage,
        size: const Size(320, 640),
        theme: offline ? ThemeMode.light : ThemeMode.dark,
      );
      server.reachable = !offline;
      await log(tester, '250');
      expect(wheels(tester), '000250');
      await tapVisible(tester, find.text('Undo'));
      expect(storage.rows(), isEmpty);
      expect(server.records, isEmpty);
      expect(wheels(tester), ' ' * 6);
      expect(find.descendant(of: indicator, matching: find.text('1')), findsNothing);
      await outlast(tester);
      expect(find.text('Undo'), findsNothing);
    });
  }

  for (final (kind, save, label, value) in [
    ('Fuel', 'Save fuel', 'Volume (L)', '2'),
    ('Charging', 'Save charging session', 'Energy delivered (kWh)', '5'),
    ('Note', 'Save note', 'Observation', 'Squeak'),
    ('Maintenance', 'Save visit', '', 'Oil change'),
  ]) {
    testWidgets('Undo a new $kind entry from the previous view', (tester) async {
      final browser = FakeBrowser(tester);
      final storage = FakeStorage();
      final server = FakeServer(signedIn: true, vehicles: [kind == 'Charging' ? ioniq : xsr]);
      await launch(tester, server, storage: storage, size: const Size(360, 740));
      server.reachable = kind != 'Fuel';
      await tapVisible(tester, button('Add').last);
      await tapVisible(tester, button(kind));
      if (label.isEmpty) {
        await tapVisible(tester, button(value));
      } else {
        await tester.enterText(capture.field(label), value);
      }
      await tapVisible(tester, button(save));
      expect(browser.address, '/');
      expect(storage.rows(), hasLength(1));
      await tapVisible(tester, find.text('Undo'));
      expect(storage.rows(), isEmpty);
      expect(server.records, isEmpty);
    });
  }

  testWidgets('Undo removes only the latest pending payment from the total', (tester) async {
    FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    server.reachable = false;
    for (final amount in ['1200', '800']) {
      await openExpense(tester);
      await tester.enterText(field(0), amount);
      await tapVisible(tester, button('Save expense'));
    }
    int total() => storage.rows().fold(0, (sum, row) => sum + int.parse(row['total_amount']! as String));
    expect(total(), 2000);
    await tapVisible(tester, find.text('Undo'));
    expect(total(), 1200);
    expect(find.descendant(of: indicator, matching: find.text('1')), findsOneWidget);
  });

  testWidgets('a failed reversal never announces success', (tester) async {
    FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    await log(tester, '250');
    server.recordsReachable = false;
    await tapVisible(tester, find.text('Undo'));
    expect(find.textContaining('Couldn’t confirm removal'), findsOneWidget);
    expect(find.text('Entry removed'), findsNothing);
    expect(server.records, hasLength(1));
    expect(storage.rows(), hasLength(1));
  });

  testWidgets('a newer version cannot be undone', (tester) async {
    FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    await log(tester, '250');
    server.records.single['version'] = 2;
    await tapVisible(tester, find.text('Undo'));
    expect(find.textContaining('The record changed'), findsOneWidget);
    expect(server.records, hasLength(1));
    expect(storage.rows(), hasLength(1));
  });
}
