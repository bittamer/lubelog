import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/drums.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/capture/presentation/reading_field.dart';
import 'package:odometrix/features/capture/presentation/target_vehicle.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';
import 'package:odometrix/features/sync/presentation/sync_indicator.dart';

import 'support.dart';

Finder button(String label) => find.widgetWithText(TextButton, label);
final numberField = find.descendant(of: find.byType(ReadingField), matching: find.byType(TextField));
final noteField = find.byType(TextField).last;
final indicator = find.byType(SyncIndicator);

/// What the wheels on Home show, blank ones as spaces.
String wheels(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byType(Drums), matching: find.byType(Text)))
    .map((digit) => digit.data)
    .join();

Future<void> openForm(WidgetTester tester) async {
  await tapVisible(tester, button('Add').last);
  await tapVisible(tester, find.widgetWithText(TextButton, 'Odometer'));
  expect(find.text('Odometer reading'), findsOneWidget);
}

Future<void> log(WidgetTester tester, String value, {String? note}) async {
  await openForm(tester);
  await tester.enterText(numberField, value);
  if (note != null) await tester.enterText(noteField, note);
  await tapVisible(tester, button('Save reading'));
}

/// Let the confirmation go away.
Future<void> outlast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await settle(tester);
}

void main() {
  testWidgets('Back, vehicle switches and a different account isolate unfinished readings', (tester) async {
    final browser = FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [avanza, xsr]), storage = FakeStorage();
    final first = await launch(tester, server, storage: storage);
    await openForm(tester);
    await tester.enterText(numberField, '0012.');
    await browser.back();
    await openForm(tester);
    expect(find.text('0012.'), findsOneWidget);
    await tapVisible(tester, find.byType(TargetVehicle));
    await tapVisible(tester, button('XSR 155').last);
    expect(tester.widget<TextField>(numberField).controller!.text, isEmpty);
    await tester.enterText(numberField, '34');
    await tapVisible(tester, find.byType(TargetVehicle));
    await tapVisible(tester, button('Avanza').last);
    expect(find.text('0012.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    server.user['id'] = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0009';
    await launch(tester, server, storage: storage, at: '/odometer');
    expect(tester.widget<TextField>(numberField).controller!.text, isEmpty);
    expect(server.records, isEmpty);
  });

  testWidgets('a reading goes from Add to the wheels, the timeline and the server', (tester) async {
    final browser = FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    expect(wheels(tester), ' ' * 6);
    expect(find.text('No odometer reading yet'), findsOneWidget);

    await log(tester, '18742.5', note: ' Before the Bandung trip ');
    expect(browser.address, '/');
    expect(find.text('Saved'), findsOneWidget);
    expect(wheels(tester), '018742');
    expect(find.text('No odometer reading yet'), findsNothing);
    expect(find.text('Pending'), findsNothing);
    expect(indicator, findsNothing);
    expect(server.readings.single, containsPair('entered_value', '18742.5'));
    expect(server.readings.single, containsPair('notes', 'Before the Bandung trip'));
    expect(storage.rows().single['sync_status'], 'synced');

    await outlast(tester);
    expect(find.text('Saved'), findsNothing);
    await tapVisible(tester, button('History'));
    expect(find.text('18,742.5\u00a0km'), findsOneWidget);
    expect(find.text('Before the Bandung trip'), findsOneWidget);
    // The form left no trace in the history.
    await browser.back();
    expect(browser.address, '/');
    await browser.back();
    expect(browser.left, isTrue);
  });

  testWidgets('offline a reading waits visibly, survives a restart and goes out once', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    server.reachable = false;
    await log(tester, '18742');
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(wheels(tester), '018742');
    expect(find.text('Pending'), findsOneWidget);
    expect(find.descendant(of: indicator, matching: find.text('1')), findsOneWidget);
    await tapVisible(tester, button('History'));
    expect(find.descendant(of: find.byType(RecordRow), matching: find.text('Pending')), findsOneWidget);
    expect(server.records, isEmpty);
    await tester.pumpWidget(const SizedBox());

    server
      ..reachable = true
      ..recordsReachable = false;
    await launch(tester, server, storage: storage);
    expect(wheels(tester), '018742');
    expect(find.text('Pending'), findsOneWidget);

    server.recordsReachable = true;
    for (final listener in page.onlineListeners.toList()) {
      listener();
    }
    await settle(tester);
    expect(find.text('Pending'), findsNothing);
    expect(indicator, findsNothing);
    expect(server.records, hasLength(1));
    expect(storage.rows(), hasLength(1));
  });

  testWidgets('a lost answer is retried by itself, later each time, and adds one record', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server);
    server.lostAnswers.add('POST readings');
    await log(tester, '18742');
    expect(find.text('Pending'), findsOneWidget);
    expect(server.records, hasLength(1));

    server.recordsReachable = false;
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(find.text('Pending'), findsOneWidget);
    server.recordsReachable = true;
    // The second wait is twice as long.
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(server.readings, hasLength(1));
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(find.text('Pending'), findsNothing);
    expect(server.readings.map((body) => body['client_id']).toSet(), hasLength(1));
    expect(server.readings, hasLength(2));
    expect(server.records, hasLength(1));
  });

  testWidgets('a failed write says so in place, keeps every entry and confirms nothing', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    storage.full = true;
    await log(tester, '18742.5', note: 'Bandung');
    for (var attempt = 0; attempt < 2; attempt++) {
      expect(find.textContaining('Not saved.'), findsOneWidget);
      expect(find.textContaining('Saved'), findsNothing);
      expect(tester.widget<TextField>(numberField).controller!.text, '18742.5');
      expect(tester.widget<TextField>(noteField).controller!.text, 'Bandung');
      expect(storage.rows(), isEmpty);
      expect(server.readings, isEmpty);
      if (attempt == 0) await tapVisible(tester, button('Save reading'));
    }
    storage.full = false;
    await tapVisible(tester, button('Save reading'));
    expect(find.textContaining('Not saved.'), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
    expect(wheels(tester), '018742');
    expect(server.records, hasLength(1));
  });

  testWidgets('a browser without safe storage is told before typing, and never saves', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server, storage: FakeStorage()..missing = true);
    await openForm(tester);
    expect(find.textContaining('can’t store records safely'), findsOneWidget);
    await tester.enterText(numberField, '18742');
    await tapVisible(tester, button('Save reading'));
    expect(find.textContaining('can’t store records safely'), findsOneWidget);
    expect(tester.widget<TextField>(numberField).controller!.text, '18742');
    expect(server.readings, isEmpty);
    await tapVisible(tester, iconButton(SignalIcons.close));
    await tapVisible(tester, button('History'));
    expect(find.text('Nothing logged yet'), findsNothing);
    expect(find.textContaining('can’t store records safely'), findsOneWidget);
  });

  testWidgets('a form opened by its address saves, returns to its page and keeps syncing', (tester) async {
    final browser = FakeBrowser(tester);
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server, at: '/history/odometer');
    server.reachable = false;
    await tester.enterText(numberField, '18742');
    await tapVisible(tester, button('Save reading'));
    expect(browser.address, '/history');
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    server.reachable = true;
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(find.text('Pending'), findsNothing);
    expect(server.records, hasLength(1));
  });

  testWidgets('two quick taps on Save add one reading', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    await openForm(tester);
    await tester.enterText(numberField, '18742');
    await tester.tap(button('Save reading'));
    await tester.tap(button('Save reading'), warnIfMissed: false);
    await settle(tester);
    expect(storage.rows(), hasLength(1));
    expect(server.readings, hasLength(1));
  });

  testWidgets('the keyboard saves too', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server);
    await openForm(tester);
    expect(tester.widget<TextField>(numberField).keyboardType, const TextInputType.numberWithOptions(decimal: true));
    await tester.showKeyboard(numberField);
    tester.testTextInput.enterText('18742');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(server.records, hasLength(1));
  });

  for (final (typed, message) in [
    ('', 'Enter the reading on the odometer.'),
    ('18742.55', 'Enter a number, such as 18,742.5.'),
    ('18.742', 'Enter a number, such as 18,742.5.'),
    ('1.2.3', 'Enter a number, such as 18,742.5.'),
    ('10000000', 'Enter at most 9,999,999.9.'),
  ]) {
    testWidgets('"$typed" is not a reading', (tester) async {
      final storage = FakeStorage();
      await launch(tester, FakeServer(signedIn: true, vehicles: [xsr]), storage: storage);
      await log(tester, typed);
      expect(find.text(message), findsOneWidget);
      expect(storage.rows(), isEmpty);
      await tester.enterText(numberField, '18,742');
      await tester.pump();
      expect(find.text(message), findsNothing);
      await tapVisible(tester, button('Save reading'));
      expect(storage.rows().single['entered_value'], '18742');
    });
  }

  testWidgets('the time starts at now, can be changed and cannot be ahead', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    await launch(tester, server);
    await openForm(tester);
    final before = DateTime.now();
    await tapVisible(tester, find.byType(DateField));
    await tapVisible(tester, button('OK'));
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final parts = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(parts.first, '12');
    await tester.enterText(parts.last, '00');
    await tester.tap(find.text('AM').last);
    await tapVisible(tester, button('OK'));
    await tester.enterText(numberField, '5');
    await tapVisible(tester, button('Save reading'));
    final at = DateTime.parse(server.readings.single['occurred_at']! as String).toLocal();
    expect(at, DateTime(before.year, before.month, before.day));
  });

  testWidgets('the last used vehicle comes first, and the form can change it', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [avanza, xsr, ioniq]), storage = FakeStorage();
    await launch(tester, server, storage: storage);
    String target() => tester.widget<TargetVehicle>(find.byType(TargetVehicle)).vehicle.name;
    await openForm(tester);
    expect(target(), 'Avanza');
    await tapVisible(tester, find.byType(TargetVehicle));
    await tapVisible(tester, find.widgetWithText(TextButton, 'XSR 155').last);
    expect(target(), 'XSR 155');
    await tester.enterText(numberField, '18742');
    await tapVisible(tester, button('Save reading'));
    expect(server.readings.single['vehicle_id'], 'x');
    await outlast(tester);

    await tapVisible(tester, button('Add').last);
    expect(target(), 'XSR 155');
    // Somebody else used this browser meanwhile. This account's own last vehicle still comes first.
    await tester.pumpWidget(const SizedBox());
    await launch(tester, server, storage: storage, saved: {kept('vehicle'): 'not-mine'}, at: '/add');
    expect(target(), 'XSR 155');
    await tester.pumpWidget(const SizedBox());
    await launch(tester, server, storage: storage, saved: {kept('vehicle'): 'i'}, at: '/add');
    expect(target(), 'Ioniq 5');
    expect(button('Fuel'), findsNothing);
    expect(find.text('Charging'), findsOneWidget);
  });

  testWidgets('miles are kept as entered, in the language of the owner', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]), storage = FakeStorage();
    await launch(tester, server, storage: storage, saved: {'language': 'id', kept('distance'): 'mi'}, at: '/odometer');
    expect(find.text('Angka odometer'), findsOneWidget);
    expect(find.text('mi'), findsOneWidget);
    await tester.enterText(numberField, '11.645,7');
    await tapVisible(tester, button('Simpan angka'));
    final row = storage.rows().single;
    expect((row['entered_value'], row['entered_unit'], row['odometer_km']), ('11645.7', 'mi', '18741.9'));
    expect(wheels(tester), '011645');
    await tapVisible(tester, button('Riwayat'));
    expect(find.text('11.645,7\u00a0mi'), findsOneWidget);
    await openSettings(tester);
    await tapVisible(tester, button('km'));
    await tapVisible(tester, button('Riwayat'));
    expect(find.text('18.741,9\u00a0km'), findsOneWidget);
  });

  testWidgets('a refused reading stays, says why and can go out later', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr]);
    server.refusals['POST readings'] = (
      409,
      {'code': 'vehicle_archived', 'detail': '', 'field_errors': <String, Object?>{}},
    );
    await launch(tester, server);
    await log(tester, '18742');
    expect(find.text('Not accepted'), findsOneWidget);
    await tapVisible(tester, button('History'));
    expect(find.textContaining('This vehicle is archived.'), findsOneWidget);
    await outlast(tester);
    await tapVisible(tester, indicator);
    expect(find.text('Not synced yet'), findsOneWidget);
    await tapVisible(tester, button('Sync now'));
    expect(find.text('Everything is synced'), findsOneWidget);
    expect(indicator, findsNothing);
    expect(server.records, hasLength(1));
  });

  testWidgets('the sync sheet counts, explains and tries again', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr])..recordsReachable = false;
    await launch(tester, server);
    await log(tester, '18742');
    await outlast(tester);
    await tapVisible(tester, indicator);
    expect(find.text('Can’t reach Odometrix'), findsOneWidget);
    expect(find.text('Never'), findsOneWidget);
    expect(find.textContaining('safe on this device'), findsOneWidget);
    server.recordsReachable = true;
    await tapVisible(tester, button('Sync now'));
    expect(find.text('Everything is synced'), findsOneWidget);
    expect(find.text('Never'), findsNothing);
  });

  testWidgets('history from other devices arrives, by month and vehicle', (tester) async {
    final server = FakeServer(
      signedIn: true,
      vehicles: [avanza, xsr, vario],
      records: [
        readingRecord('1', at: '2026-12-14T01:20:00Z', value: '18204.0'),
        readingRecord('2', vehicle: 'v', at: '2026-12-02T01:20:00Z', value: '40000.0'),
        readingRecord('3', vehicle: 'a', at: '2026-11-02T01:20:00Z', value: '48612.0'),
      ],
    );
    await launch(tester, server, at: '/history');
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.byType(RecordRow), findsNWidgets(2));
    // An archived vehicle keeps its place in the timeline, and its records come when asked for.
    await tapVisible(tester, find.widgetWithText(TextButton, '1 record isn’t on this device'));
    expect(find.byType(RecordRow), findsNWidgets(3));
    expect(find.textContaining('Vario 125 ·'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(TextButton, 'All vehicles').first);
    await tapVisible(tester, find.widgetWithText(TextButton, 'Avanza').last);
    expect(find.byType(RecordRow), findsOneWidget);
    expect(find.text('48,612\u00a0km'), findsOneWidget);
  });

  testWidgets('an empty history is only claimed once the server has said so', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr])..recordsReachable = false;
    await launch(tester, server, at: '/history');
    expect(find.text('Nothing logged yet'), findsNothing);
    expect(find.textContaining('your earlier records aren’t here yet'), findsOneWidget);
    server.recordsReachable = true;
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(find.text('Nothing logged yet'), findsOneWidget);
  });

  testWidgets('signing in as somebody else shows none of the first account’s records', (tester) async {
    final server = FakeServer(signedIn: true, vehicles: [xsr])..recordsReachable = false;
    final storage = FakeStorage();
    await launch(tester, server, storage: storage);
    await log(tester, '18742');
    await tester.pumpWidget(const SizedBox());
    server
      ..recordsReachable = true
      ..user = {...server.user, 'id': 'budi'};
    await launch(tester, server, storage: storage);
    expect(wheels(tester), ' ' * 6);
    expect(server.readings, isEmpty);
    expect(storage.names, hasLength(2));
  });

  testWidgets('screen readers hear the reading, its state and the sync button', (tester) async {
    final semantics = tester.ensureSemantics();
    final server = FakeServer(signedIn: true, vehicles: [xsr])..recordsReachable = false;
    await launch(tester, server);
    await log(tester, '18742');
    expect(find.bySemanticsLabel(RegExp('Odometer: 18,742\u00a0km[\\s\\S]*Pending')), findsOneWidget);
    expect(find.bySemanticsLabel('Sync: 1 waiting'), findsOneWidget);
    semantics.dispose();
  });

  group('meter changes', () {
    // Everything is entered on December 10, between these two.
    final now = DateTime(2026, 12, 10, 9);
    final around = [
      readingRecord('late', at: local(12, 14, 8, 20), value: '48612.0'),
      readingRecord('early', at: local(12, 1, 8, 20), value: '48204.0'),
    ];
    Finder labelled(String label) => find.descendant(
      of: find.byWidgetPredicate((widget) => widget is LabelledField && widget.label == label),
      matching: find.byType(TextField),
    );
    final warning = find.byWidgetPredicate((widget) => widget is Notice && widget.tone == NoticeTone.warning);

    testWidgets('a backdated reading that fits splits the trip and leaves the wheels alone', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [xsr], records: around);
      await launch(tester, server, now: now);
      await log(tester, '48300');
      expect(warning, findsNothing);
      expect(wheels(tester), '048612');
      await tapVisible(tester, button('History'));
      expect(find.text('+96\u00a0km'), findsOneWidget);
      expect(find.text('+312\u00a0km'), findsOneWidget);
      expect(find.byType(Caution), findsNothing);
      expect(find.textContaining('Vehicle distance'), findsNothing);
    });

    for (final (typed, other, message) in [
      ('4841', '4842', 'Lower than the 48,204\u00a0km of Dec 1, 2026'),
      ('484100', '484200', 'Higher than the 48,612\u00a0km of Dec 14, 2026'),
    ]) {
      testWidgets('backdating $typed warns first, and saved anyway it changes nothing else', (tester) async {
        final server = FakeServer(signedIn: true, vehicles: [xsr], records: around), storage = FakeStorage();
        await launch(tester, server, storage: storage, now: now);
        await log(tester, typed);
        expect(find.textContaining(message), findsOneWidget);
        expect(button('Save reading'), findsNothing);
        // The second tap of a double tap is not an answer.
        await tester.tap(button('Save anyway'));
        await settle(tester);
        expect(storage.rows(), hasLength(2));

        // Changing the number asks again.
        await tester.enterText(numberField, other);
        await tester.pump(const Duration(seconds: 1));
        expect(warning, findsNothing);
        await tapVisible(tester, button('Save reading'));
        expect(warning, findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tapVisible(tester, button('Save anyway'));
        expect(find.text('Saved'), findsOneWidget);
        expect(server.records, hasLength(3));
        expect(wheels(tester), '048612');
        expect(find.byType(Caution), findsNothing);

        await tapVisible(tester, button('History'));
        expect(find.text('Doesn’t fit the readings around it, so it isn’t counted.'), findsOneWidget);
        expect(find.text('+408\u00a0km'), findsOneWidget);
        expect(find.textContaining('+'), findsOneWidget, reason: 'no other trip was made up');
      });
    }

    testWidgets('a replacement keeps the vehicle distance and shows the new odometer', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [xsr], records: around);
      await launch(tester, server, now: DateTime(2026, 12, 20, 9));
      await openForm(tester);
      await tester.enterText(numberField, '0');
      await tapVisible(tester, button('Save reading'));
      expect(find.textContaining('say below if the odometer was replaced'), findsOneWidget);
      await tapVisible(tester, button('Replaced'));
      expect(warning, findsNothing);
      expect(find.text('Reading on the new odometer'), findsOneWidget);

      await tester.enterText(labelled('Last reading of the old odometer (km)'), '4870');
      await tapVisible(tester, button('Save reading'));
      expect(find.textContaining('The odometer already showed 48,612\u00a0km on Dec 14, 2026'), findsOneWidget);
      await tester.enterText(labelled('Last reading of the old odometer (km)'), '48,700');
      await tester.pump(const Duration(seconds: 1));
      await tapVisible(tester, button('Save reading'));
      expect(server.readings.single, containsPair('meter_change', 'replacement'));
      expect(server.readings.single, containsPair('meter_end_value', '48700'));
      expect(wheels(tester), '000000');
      expect(find.text('Vehicle distance'), findsOneWidget);
      expect(find.text('48,700\u00a0km'), findsOneWidget);
      expect(find.byType(Caution), findsNothing);

      await tapVisible(tester, button('History'));
      expect(find.text('Odometer replaced. The old one ended at 48,700\u00a0km.'), findsOneWidget);
      expect(find.text('Vehicle distance 48,700\u00a0km'), findsOneWidget);
      expect(find.text('+88\u00a0km'), findsOneWidget);
    });

    testWidgets('without the old reading the distance is a minimum and says so', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [xsr], records: around);
      await launch(tester, server, now: DateTime(2026, 12, 20, 9));
      await openForm(tester);
      await tester.enterText(numberField, '12');
      await tapVisible(tester, button('Replaced'));
      await tapVisible(tester, button('Save reading'));
      expect(server.readings.single['meter_end_value'], isNull);
      expect(find.text('At least 48,612\u00a0km'), findsOneWidget);
      expect(find.text('Some distance is unknown. History shows where.'), findsOneWidget);
      await tapVisible(tester, button('History'));
      expect(find.textContaining('The old odometer’s last reading is missing'), findsOneWidget);
      expect(find.text('Vehicle distance at least 48,612\u00a0km'), findsOneWidget);
    });

    testWidgets('a rollover suggests where, and needs a number above the reading', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [xsr],
        records: [readingRecord('early', at: local(12, 1, 8, 20), value: '99688.0')],
      );
      await launch(tester, server, now: now);
      await openForm(tester);
      await tester.enterText(numberField, '40');
      await tapVisible(tester, button('Rolled over'));
      final limit = labelled('Rolls over at (km)');
      expect(tester.widget<TextField>(limit).controller!.text, '100,000');
      for (final (typed, message) in [
        ('', 'Enter the number at which the odometer starts again.'),
        ('40', 'Enter a number above the reading.'),
        ('10000001', 'Enter at most 10,000,000.'),
      ]) {
        await tester.enterText(limit, typed);
        await tapVisible(tester, button('Save reading'));
        expect(find.text(message), findsOneWidget);
      }
      expect(server.readings, isEmpty);
      await tester.enterText(limit, '100000');
      await tapVisible(tester, button('Save reading'));
      expect(wheels(tester), '000040');
      expect(find.text('100,040\u00a0km'), findsOneWidget);
      await tapVisible(tester, button('History'));
      expect(find.text('Rolled over at 100,000\u00a0km.'), findsOneWidget);
      expect(find.text('+352\u00a0km'), findsOneWidget);
    });

    testWidgets('an odometer past 100,000 mi is suggested the next round number', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [xsr],
        records: [readingRecord('early', at: local(12, 1, 8, 20), value: '100000.5', unit: 'mi', km: '160935.2')],
      );
      await launch(tester, server, now: now, saved: {kept('distance'): 'mi'}, at: '/odometer');
      await tapVisible(tester, button('Rolled over'));
      expect(tester.widget<TextField>(labelled('Rolls over at (mi)')).controller!.text, '1,000,000');
    });

    testWidgets('an unexplained drop is flagged where it happened, for that vehicle only', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza, xsr],
        records: [
          readingRecord('fallen', at: local(12, 9, 8, 20), value: '312.0'),
          readingRecord('b', at: local(12, 5, 8, 20), value: '48612.0'),
          readingRecord('other', vehicle: 'a', at: local(12, 4, 8, 20), value: '5.0'),
          readingRecord('a', at: local(12, 1, 8, 20), value: '48204.0'),
        ],
      );
      await launch(tester, server, now: now, at: '/history');
      expect(find.byType(Caution), findsOneWidget);
      expect(find.textContaining('Lower than the reading before it.'), findsOneWidget);
      expect(find.text('Vehicle distance at least 48,612\u00a0km'), findsOneWidget);
      expect(find.textContaining('−'), findsNothing, reason: 'no trip is negative');
    });
  });
}
