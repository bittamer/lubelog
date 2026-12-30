import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/history/presentation/record_row.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';

import 'support.dart';

Finder button(String text) => find.widgetWithText(TextButton, text);
Finder field(String text) =>
    find.descendant(of: find.widgetWithText(LabelledField, text), matching: find.byType(TextField));

void main() {
  testWidgets('restart restores itemized draft and receipt, Repeat omits amounts and receipt', (tester) async {
    final storage = FakeStorage(), server = FakeServer(signedIn: true, vehicles: [xsr]);
    final first = await launch(tester, server, at: '/maintenance', storage: storage);
    await tester.enterText(field('Work performed'), 'Service chain');
    await tapVisible(tester, find.text('Workshop, tasks and more'));
    await tapVisible(tester, button('Add task'));
    await tester.enterText(field('Task'), 'Adjust chain');
    await tester.enterText(field('Amount (IDR)'), '0');
    page.nextFiles = [picked('work.pdf', smallPdf)];
    await tapVisible(tester, button('Choose files'));
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    await launch(tester, server, at: '/maintenance', storage: storage);
    expect(find.text('work.pdf'), findsOneWidget);
    expect(tester.widget<TextField>(field('Task')).controller!.text, 'Adjust chain');
    expect(tester.widget<TextField>(field('Amount (IDR)')).controller!.text, '0');
    await tapVisible(tester, button('Save visit'));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow));
    await tapVisible(tester, button('Repeat'));
    expect(tester.widget<TextField>(field('Task')).controller!.text, 'Adjust chain');
    expect(find.text('work.pdf'), findsNothing);
    expect(tester.widget<TextField>(field('Amount (IDR)')).controller!.text, isEmpty);
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('maintenance form in ${theme.name}', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [xsr]),
        theme: theme,
        size: const Size(375, 812),
        reducedMotion: true,
        at: '/maintenance',
        now: DateTime(2026, 12, 30, 9, 45),
      );
      await tapVisible(tester, button('Oil change'));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/maintenance-${theme.name}.png'));
    });

    testWidgets('description alone saves on a narrow phone in $theme', (tester) async {
      final browser = FakeBrowser(tester);
      final server = FakeServer(signedIn: true, vehicles: [xsr]);
      await launch(tester, server, theme: theme, size: const Size(320, 640), reducedMotion: true);
      await tapVisible(tester, button('Add').last);
      await tapVisible(tester, button('Maintenance'));
      expect(browser.address, '/maintenance');
      expect(find.text('Chain service'), findsOneWidget);
      await tapVisible(tester, button('Oil change'));
      await tapVisible(tester, button('Save visit'));
      expect(browser.address, '/');
      expect(server.records.single['description'], 'Oil change');
      expect(server.records.single['total_amount'], isNull);
      expect(server.records.single['reading'], isNull);
      await tapVisible(tester, button('History'));
      expect(find.text('Total unknown'), findsOneWidget);
    });
  }

  testWidgets('a failed save keeps the visit and receipt, then retries once across restart', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    final first = await launch(tester, server, storage: storage, at: '/history/maintenance');
    await tapVisible(tester, find.text('Repair'));
    await tester.enterText(field('Work performed'), 'Drive service');
    await tester.enterText(field('Total (IDR)'), '0');
    await tester.enterText(field('Odometer (optional) (km)'), '1250.5');
    page.nextFiles = [picked('receipt.pdf', smallPdf)];
    await tapVisible(tester, button('Choose files'));
    await tapVisible(tester, find.text('Workshop, tasks and more'));
    await tester.enterText(field('Workshop'), 'Bandung');
    await tapVisible(tester, button('Add task'));
    await tester.enterText(field('Task'), 'Chain adjustment');
    await tester.enterText(field('Amount (IDR)'), '12.345');
    await tester.enterText(field('Tags (comma separated)'), 'warranty, drive');
    await tester.enterText(field('Note (optional)'), 'Covered');
    storage.full = true;
    await tapVisible(tester, button('Save visit'));
    expect(find.textContaining('Not saved.'), findsOneWidget);
    expect(storage.rows(), isEmpty);
    expect(server.records, isEmpty);
    storage.full = false;
    server.reachable = false;
    await tapVisible(tester, button('Save visit'));
    expect(find.text('Free'), findsOneWidget);
    expect(storage.rows().single['total_amount'], '0');
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    server
      ..reachable = true
      ..lostAnswers.add('POST maintenance');
    await launch(tester, server, at: '/history', storage: storage);
    expect(server.records, hasLength(1));
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(server.records, hasLength(1));
    expect(server.attachments.single['record_client_id'], server.records.single['client_id']);
    expect(storage.rows().single['sync_status'], 'synced');
    expect(find.text('1,250.5\u00a0km'), findsOneWidget);
    await tapVisible(tester, find.byType(RecordRow));
    for (final text in ['Repair', 'Bandung', 'warranty, drive', 'receipt.pdf', 'Chain adjustment · 12.345 IDR']) {
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('backdate a custom upgrade and offer it first next time', (tester) async {
    final browser = FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server, at: '/history/maintenance', now: DateTime(2026, 12, 28, 11, 5));
    await tapVisible(tester, find.text('Upgrade'));
    await tester.enterText(field('Work performed'), 'Fit luggage rack');
    await tapVisible(tester, find.byType(DateField).first);
    await tester.tap(find.text('17'));
    await tester.tap(find.text('OK'));
    await settle(tester);
    await tapVisible(tester, button('Save visit'));
    final saved = server.records.single;
    expect(DateTime.parse(saved['occurred_at']! as String).toLocal(), DateTime(2026, 12, 17, 11, 5));
    expect(saved['maintenance'], containsPair('category', 'upgrade'));
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tapVisible(tester, button('Add').last);
    await tapVisible(tester, button('Maintenance'));
    expect(tester.getTopLeft(button('Fit luggage rack')).dx, lessThan(tester.getTopLeft(button('Oil change')).dx));
    await browser.back();
    expect(browser.address, '/history');
  });

  testWidgets('electric car suggestions and invalid amounts', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [ioniq]);
    await launch(tester, server, at: '/maintenance');
    expect(find.text('Oil change'), findsNothing);
    expect(find.text('Tire rotation'), findsOneWidget);
    await tapVisible(tester, button('Battery check'));
    await tester.enterText(field('Total (IDR)'), '1.1234');
    await tapVisible(tester, button('Save visit'));
    expect(find.textContaining('Check each task'), findsOneWidget);
    expect(server.records, isEmpty);
  });
}
