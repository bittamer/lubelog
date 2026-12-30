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
  testWidgets('Repeat protects an existing note draft and its tags', (tester) async {
    final storage = FakeStorage(), server = FakeServer(signedIn: true, vehicles: [xsr]);
    final first = await launch(tester, server, at: '/note', storage: storage);
    await tester.enterText(field('Observation'), 'First note');
    await tapVisible(tester, button('Save note'));
    await tapVisible(tester, button('Add').last);
    await tapVisible(tester, button('Note'));
    await tester.enterText(field('Observation'), 'Unfinished');
    await tester.enterText(field('Tags (comma separated)'), 'rain, ');
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    final second = await launch(tester, server, at: '/history', storage: storage);
    await tapVisible(tester, find.byType(RecordRow));
    await tapVisible(tester, button('Repeat'));
    expect(find.textContaining('existing draft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    second.dispose();
    await launch(tester, server, at: '/note', storage: storage);
    expect(find.text('Unfinished'), findsOneWidget);
    expect(find.text('rain, '), findsOneWidget);
    await tapVisible(tester, button('Start over'));
    await tapVisible(tester, button('Cancel'));
    expect(find.text('Unfinished'), findsOneWidget);
    await tapVisible(tester, button('Start over'));
    await tapVisible(tester, button('Start over').last);
    expect(tester.widget<TextField>(field('Observation')).controller!.text, isEmpty);
    expect(server.records, hasLength(1));
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('note form in ${theme.name}', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [xsr])..records = [readingRecord('previous')],
        theme: theme,
        size: const Size(375, 812),
        reducedMotion: true,
        at: '/note',
        now: DateTime(2026, 12, 30, 9, 45),
      );
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/note-${theme.name}.png'));
    });
    testWidgets('a note needs only text on a narrow phone in $theme', (tester) async {
      final browser = FakeBrowser(tester);
      final server = FakeServer(signedIn: true, vehicles: [xsr]);
      await launch(tester, server, theme: theme, size: const Size(320, 640), reducedMotion: true);
      await tapVisible(tester, button('Add').last);
      await tapVisible(tester, button('Note'));
      expect(browser.address, '/note');
      await tapVisible(tester, button('Save note'));
      expect(find.text('Write an observation.'), findsOneWidget);
      await tester.enterText(field('Observation'), '  Brake squeal  ');
      await tapVisible(tester, button('Save note'));
      expect(browser.address, '/');
      expect(server.records.single['notes'], 'Brake squeal');
      expect(server.records.single['reading'], isNull);
      await tapVisible(tester, button('History'));
      expect(find.text('Brake squeal'), findsOneWidget);
      expect(find.text('Odometer reading'), findsNothing);
    });
  }

  testWidgets('offline observation, related record, reading and file replay once after restart', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    server.records = [readingRecord('previous', value: '100'), readingRecord('different', vehicle: 'a', value: '999')];
    final first = await launch(tester, server, storage: storage, at: '/history/note', now: DateTime(2026, 12, 30));
    await tester.enterText(field('Observation'), 'Front brake squeaks');
    await tester.enterText(field('Odometer (optional) (km)'), '1250.5');
    await tester.enterText(field('Tags (comma separated)'), 'rain, brakes, rain');
    await tapVisible(tester, find.text('No link'));
    expect(find.textContaining('999'), findsNothing);
    await tapVisible(tester, find.textContaining('100').last);
    page.nextFiles = [picked('brakes.pdf', smallPdf)];
    await tapVisible(tester, button('Choose files'));
    server.reachable = false;
    await tapVisible(tester, button('Save note'));
    expect(find.text('Front brake squeaks'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    server
      ..reachable = true
      ..lostAnswers.add('POST notes');
    final browser = FakeBrowser(tester);
    await launch(tester, server, at: '/history', storage: storage);
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(server.readings, hasLength(2));
    expect(server.readings.first, server.readings.last);
    final note = server.records.singleWhere((row) => row['record_type'] == 'note');
    expect(note['note'], {
      'tags': ['rain', 'brakes'],
      'related_id': 'server-previous',
    });
    expect(server.attachments.single['record_client_id'], note['client_id']);
    expect(storage.rows().singleWhere((row) => row['record_type'] == 'note')['sync_status'], 'synced');
    expect(find.text('1,250.5\u00a0km'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(RecordRow, 'Front brake squeaks'));
    expect(find.text('rain, brakes'), findsOneWidget);
    expect(find.text('brakes.pdf'), findsOneWidget);
    await tapVisible(tester, find.textContaining('100').last);
    expect(find.text('Odometer reading'), findsOneWidget);
    await browser.back();
    expect(find.text('rain, brakes'), findsOneWidget);
  });
}
