import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';

import 'support.dart';

Finder button(String label) => find.widgetWithText(TextButton, label);
Finder field(int index) => find.byType(TextField).at(index);

Future<void> openExpense(WidgetTester tester) async {
  await tapVisible(tester, button('Add').last);
  await tapVisible(tester, button('Expense'));
}

void main() {
  testWidgets('restart restores raw expense, Repeat to local confirmation within five seconds', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    final first = await launch(tester, server, storage: storage, at: '/expense', now: DateTime(2026, 12, 1));
    await tester.enterText(field(0), '5.');
    await tester.enterText(field(1), 'Station');
    await tester.enterText(field(2), '123');
    await settle(tester);
    expect(storage.rows(), isEmpty);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    await launch(tester, server, storage: storage, at: '/expense', now: DateTime(2026, 12, 2));
    server.reachable = false;
    expect(find.text('5.'), findsOneWidget);
    await tester.enterText(field(0), '5000');
    await tapVisible(tester, button('Save expense'));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow));
    final start = tester.binding.clock.now();
    await tapVisible(tester, button('Repeat'));
    expect(find.text('Station'), findsOneWidget);
    expect(tester.widget<TextField>(field(2)).controller!.text, isEmpty);
    await tapVisible(tester, button('Save expense'));
    expect(find.text("Saved on this device"), findsOneWidget);
    final elapsed = tester.binding.clock.now().difference(start);
    debugPrint("Repeat expense to confirmation: $elapsed");
    expect(elapsed, lessThanOrEqualTo(const Duration(seconds: 5)));
    expect(storage.rows(), hasLength(2));
    expect(storage.rows().map((r) => r['occurred_at']).toSet(), hasLength(2));
    expect(storage.rows().where((r) => r['entered_value'] == null), hasLength(1));
    expect(storage.rows().every((r) => r['total_amount'] == '5000'), isTrue);
    await openExpense(tester);
    expect(tester.widget<TextField>(field(0)).controller!.text, isEmpty);
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('expense on a phone in ${theme.name}', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [xsr]),
        theme: theme,
        size: const Size(375, 812),
        reducedMotion: true,
        now: DateTime(2026, 12, 30, 9, 45),
      );
      await openExpense(tester);
      await tester.enterText(field(0), '5000');
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/expense-${theme.name}.png'));
    });
  }

  testWidgets('invalid amounts, Back and full storage preserve the expense until it is saved', (tester) async {
    final browser = FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    await openExpense(tester);
    for (final value in ['', '-1', '1.0001', '100000000000000']) {
      await tester.enterText(field(0), value);
      await tapVisible(tester, button('Save expense'));
      expect(find.textContaining('Enter an amount'), findsOneWidget);
      expect(storage.rows(), isEmpty);
    }
    await tester.enterText(field(0), '99999999999999.123');
    await tester.enterText(field(1), 'Station');
    await tester.enterText(field(2), '18742.5');
    await browser.back();
    await openExpense(tester);
    expect(tester.widget<TextField>(field(1)).controller!.text, 'Station');
    storage.full = true;
    await tapVisible(tester, button('Save expense'));
    expect(find.textContaining('Expense not saved'), findsOneWidget);
    expect(storage.rows(), isEmpty);
    expect(server.records, isEmpty);
    storage.full = false;
    server.reachable = false;
    await tapVisible(tester, button('Save expense'));
    final row = storage.rows().single;
    expect(row['entered_value'], '18742.5');
    expect(row['total_amount'], '99999999999999.123');
    expect(row['currency'], 'IDR');
    await tapVisible(tester, button('History'));
    expect(find.byType(RecordRow), findsOneWidget);
    expect(find.text('Parking · Station'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(RecordRow), matching: find.textContaining('99,999,999,999,999.123')),
      findsOneWidget,
    );
    await openExpense(tester);
    expect(find.text('Saved on this device'), findsNothing);
    await tapVisible(tester, button('Parking · Station'));
    expect(tester.widget<TextField>(field(1)).controller!.text, 'Station');
    expect(tester.widget<TextField>(field(0)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(field(2)).controller!.text, isEmpty);
  });

  testWidgets('other categories fit a narrow Indonesian phone with the keyboard up', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(
      tester,
      server,
      storage: storage,
      size: const Size(280, 650),
      at: '/expense',
      device: const [Locale('id')],
    );
    server.reachable = false;
    await tapVisible(tester, find.text('Parkir').first);
    await tapVisible(tester, find.text('Registrasi dan pajak').last);
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(field(0), '12.345,67');
    await tapVisible(tester, button('Simpan pengeluaran'));
    expect(storage.rows().single['expense_json'], contains('registration_tax'));
    expect(storage.rows().single['total_amount'], '12345.67');
  });
}
