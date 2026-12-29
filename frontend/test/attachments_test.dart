import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/platform/pdf_memory.dart' as pdf;
import 'package:odometrix/app/sheet.dart';
import 'package:odometrix/features/attachments/presentation/file_row.dart';
import 'package:odometrix/features/attachments/presentation/file_screen.dart';
import 'package:odometrix/features/capture/presentation/reading_field.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';
import 'package:odometrix/features/sync/presentation/sync_indicator.dart';

import 'support.dart';

Finder button(String label) => find.widgetWithText(TextButton, label);
final numberField = find.descendant(of: find.byType(ReadingField), matching: find.byType(TextField));
Finder row(String name) => find.ancestor(of: find.text(name), matching: find.byType(FileRow));
Finder removeButton(String name) => find.descendant(of: row(name), matching: find.byType(RoundButton));

Future<void> choose(WidgetTester tester, List<page.PickedFile> files, {String by = 'Choose files'}) async {
  page.nextFiles = files;
  await tapVisible(tester, button(by));
}

final nota = picked('nota.jpg', smallPhoto), faktur = picked('faktur.pdf', smallPdf);

void main() {
  testWidgets('a failed change feed cannot confirm that a linked file is gone', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr])..recordsReachable = false;
    await launch(tester, server, at: '/vehicles/x/file?file=nothing');
    await settleUntil(tester, () => button('Try again').evaluate().isNotEmpty);
    expect(find.textContaining('isn’t on this device'), findsOneWidget);
    server.recordsReachable = true;
    await tapVisible(tester, button('Try again'));
    expect(find.textContaining('isn’t in your garage any more'), findsOneWidget);
  });

  testWidgets('a reading takes several files along, and they open from History', (tester) async {
    final browser = FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage, at: '/history/odometer');
    await tester.enterText(numberField, '18742');
    await choose(tester, [nota, faktur, picked('extra.pdf', smallPdf)]);
    await choose(tester, [picked('camera.jpg', smallPhoto)], by: 'Take photo');
    expect(page.pickedWithCamera, [false, true]);
    expect(find.byType(FileRow), findsNWidgets(4));
    expect(storage.allFiles, isEmpty, reason: 'nothing is saved before Save');

    // One can be opened and another dropped without losing the rest of the form.
    await tapVisible(tester, find.text('nota.jpg'));
    expect(find.byType(FileScreen), findsOneWidget);
    expect(browser.address, startsWith('/history/odometer/file?file='));
    await browser.back();
    expect(find.byType(FileScreen), findsNothing);
    expect(tester.widget<TextField>(numberField).controller!.text, '18742');
    await tapVisible(tester, removeButton('extra.pdf'));
    expect(find.byType(FileRow), findsNWidgets(3));

    await tapVisible(tester, button('Save reading'));
    expect(browser.address, '/history');
    expect(server.records, hasLength(1));
    // Files saved in one millisecond are sent in client ID order.
    expect(server.attachments.map((file) => file['name']), unorderedEquals(['nota.jpg', 'faktur.pdf', 'camera.jpg']));
    expect(server.attachments.map((file) => file['record_client_id']).toSet(), {server.records.single['client_id']});
    expect(find.text('3 files'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);

    // Let the confirmation go away.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tapVisible(tester, find.byType(RecordRow));
    expect(browser.address, startsWith('/history/record?record='));
    expect(find.byType(FileRow), findsNWidgets(3));
    pdf.nextPdfPages = [smallPhoto, smallPhoto];
    await tapVisible(tester, find.text('faktur.pdf'));
    expect(find.text('Page 1 of 2'), findsOneWidget);
    await tapVisible(tester, iconButton(SignalIcons.right));
    expect(find.text('Page 2 of 2'), findsOneWidget);
    await tapVisible(tester, button('Save a copy'));
    expect(page.savedCopies['faktur.pdf'], smallPdf);
    await tapVisible(tester, iconButton(SignalIcons.close));
    expect(browser.address, startsWith('/history/record?record='));
    expect(find.byType(FileRow), findsNWidgets(3));
    await browser.back();
    expect(browser.address, '/history');
    expect(find.byType(FileRow), findsNothing);
  });

  testWidgets('offline, files wait visibly, survive a restart and go out once', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    final first = await launch(tester, server, storage: storage, at: '/history/odometer');
    server.reachable = false;
    await tester.enterText(numberField, '18742');
    await choose(tester, [nota, faktur]);
    await tapVisible(tester, button('Save reading'));
    expect(find.text('2 files'), findsOneWidget);
    expect(find.descendant(of: find.byType(SyncIndicator), matching: find.text('3')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    // Its timer would otherwise go on sending behind the back of the next launch.
    first.dispose();

    // The record gets through. The first upload arrives, but its answer does not.
    server
      ..reachable = true
      ..lostAnswers.add('PUT attachment');
    await launch(tester, server, storage: storage, at: '/history');
    expect(server.records, hasLength(1));
    expect(server.attachments, hasLength(1));
    expect(find.descendant(of: find.byType(RecordRow), matching: find.text('Pending')), findsOneWidget);
    await tester.pump(SyncController.firstRetry);
    await settleUntil(tester, () => server.uploads.length == 3 && find.text('Pending').evaluate().isEmpty);
    expect(find.text('Pending'), findsNothing);
    expect(find.byType(SyncIndicator), findsNothing);
    expect(server.attachments, hasLength(2));
    expect(server.uploads, hasLength(3));
    expect(server.uploads.map((upload) => upload.id).toSet(), hasLength(2));
  });

  testWidgets('full storage says so, saves nothing and keeps the form with its files', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage()..room = 40;
    await launch(tester, server, storage: storage, at: '/history/odometer');
    await tester.enterText(numberField, '18742');
    await choose(tester, [nota, faktur]);
    for (var attempt = 0; attempt < 2; attempt++) {
      await tapVisible(tester, button('Save reading'));
      expect(find.textContaining('couldn’t store the reading and its files'), findsOneWidget);
      expect(find.byType(FileRow), findsNWidgets(2));
      expect(tester.widget<TextField>(numberField).controller!.text, '18742');
      expect(storage.rows(), isEmpty);
      expect(storage.allFiles, isEmpty);
    }
    // Without the photo it fits.
    await tapVisible(tester, removeButton('nota.jpg'));
    await tapVisible(tester, button('Save reading'));
    expect(server.records, hasLength(1));
    expect(server.attachments.single['name'], 'faktur.pdf');
  });

  testWidgets('unusable files are named and the others stay', (tester) async {
    await launch(tester, FakeServer(signedIn: true, vehicles: [xsr]), at: '/odometer');
    await choose(tester, [
      picked('notes.docx', Uint8List.fromList([80, 75, 3, 4])),
      (name: 'scan.pdf', size: 15 * 1024 * 1024 + 1, bytes: null),
      faktur,
    ]);
    expect(find.text('“notes.docx” isn’t a photo or a PDF.'), findsOneWidget);
    expect(find.text('“scan.pdf” is larger than 15 MB.'), findsOneWidget);
    expect(find.byType(FileRow), findsOneWidget);
    await choose(tester, const []);
    expect(find.textContaining('notes.docx'), findsNothing);
    expect(find.byType(FileRow), findsOneWidget);
  });

  testWidgets('a computer without a camera only offers files', (tester) async {
    await launch(tester, FakeServer(signedIn: true, vehicles: [xsr]), at: '/odometer', camera: false);
    expect(button('Choose files'), findsOneWidget);
    expect(button('Take photo'), findsNothing);
  });

  testWidgets('documents belong to the vehicle and can be removed one by one', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [avanza, xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage, at: '/vehicles/x');
    await choose(tester, [nota, faktur]);
    expect(find.byType(FileRow), findsNWidgets(2));
    expect(server.attachments.map((file) => (file['vehicle_id'], file['record_client_id'])).toSet(), {('x', null)});
    expect(storage.allFiles, hasLength(2));

    await tapVisible(tester, removeButton('nota.jpg'));
    expect(find.text('Remove “nota.jpg” for good?'), findsOneWidget);
    await tapVisible(tester, button('Keep'));
    expect(find.byType(FileRow), findsNWidgets(2));

    // Out of reach nothing changes, and the app does not pretend.
    server.attachmentsReachable = false;
    await tapVisible(tester, removeButton('nota.jpg'));
    await tapVisible(tester, button('Remove'));
    expect(find.textContaining('this file wasn’t removed'), findsOneWidget);
    expect(find.byType(FileRow), findsNWidgets(2));
    server.attachmentsReachable = true;
    await tapVisible(tester, button('Remove'));
    expect(find.byType(FileRow), findsOneWidget);
    expect(server.attachments.single['name'], 'faktur.pdf');
    expect(storage.allFiles.single, smallPdf);

    await tester.pumpWidget(const SizedBox());
    await launch(tester, server, storage: storage, at: '/vehicles/a');
    expect(find.byType(FileRow), findsNothing);
  });

  testWidgets('documents that do not fit stay in the list until they do', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage()..room = 40;
    await launch(tester, server, storage: storage, at: '/vehicles/x');
    await choose(tester, [faktur, nota]);
    expect(server.attachments.single['name'], 'faktur.pdf');
    expect(find.textContaining('couldn’t store 1 file.'), findsOneWidget);
    expect(find.descendant(of: row('nota.jpg'), matching: find.text('Not stored')), findsOneWidget);
    await tapVisible(tester, find.text('nota.jpg'));
    expect(find.byType(FileScreen), findsOneWidget);
    await tapVisible(tester, iconButton(SignalIcons.close));
    await tapVisible(tester, button('Try again'));
    expect(find.text('Not stored'), findsOneWidget);

    storage.room = null;
    await tapVisible(tester, button('Try again'));
    expect(find.text('Not stored'), findsNothing);
    expect(find.byType(FileRow), findsNWidgets(2));
    expect(server.attachments, hasLength(2));
  });

  testWidgets('a file from another device is fetched once, then opens offline', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    server.attachments = [attachment('theirs', 'polis.jpg', size: smallPhoto.length)];
    server.contents['theirs'] = smallPhoto;
    final storage = FakeStorage();
    await launch(tester, server, storage: storage, at: '/vehicles/x');
    server.reachable = false;
    await tapVisible(tester, find.text('polis.jpg'));
    expect(find.textContaining('isn’t on this device'), findsOneWidget);
    expect(button('Save a copy'), findsNothing);
    server.reachable = true;
    await tapVisible(tester, button('Try again'));
    expect(button('Save a copy'), findsOneWidget);
    expect(storage.allFiles.single, smallPhoto);

    await tapVisible(tester, iconButton(SignalIcons.close));
    server.reachable = false;
    await tapVisible(tester, find.text('polis.jpg'));
    expect(button('Save a copy'), findsOneWidget);
    expect(server.requests.where((request) => request.endsWith('/content/')), hasLength(2));
  });

  testWidgets('a file the server lost, a broken PDF and an unknown address explain themselves', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr])..attachments = [attachment('gone', 'polis.jpg')];
    await launch(tester, server, at: '/vehicles/x');
    await tapVisible(tester, find.text('polis.jpg'));
    expect(find.textContaining('isn’t in your garage any more'), findsOneWidget);
    await tapVisible(tester, iconButton(SignalIcons.close));
    await choose(tester, [faktur]);
    await tapVisible(tester, find.text('faktur.pdf'));
    expect(find.textContaining('can’t be shown here'), findsOneWidget);
    await tapVisible(tester, button('Save a copy'));
    expect(page.savedCopies['faktur.pdf'], smallPdf);
    await tester.pumpWidget(const SizedBox());

    final browser = FakeBrowser(tester);
    await launch(tester, server, at: '/vehicles/x/file?file=nothing');
    expect(find.textContaining('isn’t in your garage any more'), findsOneWidget);
    await tapVisible(tester, iconButton(SignalIcons.close));
    expect(browser.address, '/vehicles/x');
  });

  testWidgets('a session that ended during a download leads back to sign-in', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr])..attachments = [attachment('one', 'polis.jpg')];
    await launch(tester, server, at: '/vehicles/x');
    server.signedIn = false;
    await tapVisible(tester, find.text('polis.jpg'));
    expect(signInButton, findsOneWidget);
  });

  testWidgets('a refused file says why, and can be dropped even without access', (tester) async {
    Map<String, Object?> body(String code) => {'code': code, 'detail': '', 'field_errors': <String, Object?>{}};
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    server.refusals['PUT attachment'] = (403, body('permission_denied'));
    await launch(tester, server, at: '/vehicles/x');
    await choose(tester, [faktur]);
    expect(find.text('Not accepted'), findsOneWidget);
    expect(find.textContaining('no longer add files'), findsOneWidget);
    server.refusals['DELETE attachment'] = (403, body('permission_denied'));
    await tapVisible(tester, removeButton('faktur.pdf'));
    await tapVisible(tester, button('Remove'));
    expect(find.byType(FileRow), findsNothing);
    expect(find.byType(SyncIndicator), findsNothing);
  });

  testWidgets('an archived vehicle shows its documents and takes no more', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr, vario])
      ..attachments = [attachment('one', 'stnk.pdf', vehicle: 'v')];
    await launch(tester, server, at: '/vehicles/v');
    expect(find.byType(FileRow), findsOneWidget);
    expect(button('Choose files'), findsNothing);
  });

  testWidgets('deleting a vehicle clears its files from this device', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [avanza, xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage, at: '/vehicles/x');
    server.attachmentsReachable = false;
    await choose(tester, [faktur]);
    expect(storage.allFiles, hasLength(1));
    await tapVisible(tester, button('Delete permanently'));
    await tapVisible(tester, button('Delete XSR 155 permanently'));
    expect(storage.allFiles, isEmpty);
    expect(storage.rows('local_attachments'), isEmpty);
  });

  testWidgets('screen readers hear what a file is, how to open it and how to remove it', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = FakeServer(signedIn: true, vehicles: [xsr])..attachments = [attachment('one', 'stnk.pdf')];
    await launch(tester, server, at: '/vehicles/x');
    await tester.ensureVisible(find.byType(FileRow));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'^stnk\.pdf\s+PDF · 1\u00a0KB$')), findsOneWidget);
    expect(find.bySemanticsLabel('Remove stnk.pdf'), findsOneWidget);
    semantics.dispose();
  });
}
