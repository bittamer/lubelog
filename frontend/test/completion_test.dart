import 'package:decimal/decimal.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/api/generated/odometrix_api.dart' show MeterChange, Reminder;
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/features/care/domain/completion.dart';
import 'package:odometrix/features/care/presentation/completion_fields.dart';
import 'package:odometrix/features/care/presentation/reminder_sheet.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';

import 'care_test.dart' show button, field, inSheet, shown;
import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);
const _oil = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0301', _chain = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0302';
const _policy = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0303', _account = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';
const _nbsp = '\u00a0';

Map<String, Object?> oil({bool fixed = false, String title = 'Oil change', int? every}) => reminder(
  _oil,
  title,
  km: '20000.0',
  far: '5000.0',
  fixed: fixed,
  every: every,
  date: every == null ? null : '2027-01-15',
);

Map<String, Object?> policy({String title = 'Pay insurance', String currency = 'IDR'}) => reminder(
  _policy,
  title,
  date: '2027-01-15',
  every: 1,
  period: 'year',
  fixed: true,
  payment: {'category': 'insurance', 'total_amount': '1250000.000', 'currency': currency},
);

FakeServer garage(List<Map<String, Object?>> reminders, {List<Map<String, Object?>> records = const []}) => FakeServer(
  signedIn: true,
  vehicles: [xsr],
  records: [
    readingRecord('r', at: local(12, 28, 8, 20), value: '19480.0'),
    ...records,
  ],
)..reminders = reminders;

String typed(WidgetTester tester, String label) => tester.widget<TextField>(field(label)).controller!.text;
Finder tick(String text) =>
    find.descendant(of: find.byType(CompletionFields), matching: find.widgetWithText(TickRow, text));
bool ticked(WidgetTester tester, String text) => tester.widget<TickRow>(tick(text)).value;

/// What Care says about the only thing to do.
List<String> care(WidgetTester tester) => shown(tester).skip(3).toList();

Map<String, String> get _saved => {'account': page.savedPreferences['account']!};

/// Choose a day of this month in the form's date field.
Future<void> pickDay(WidgetTester tester, String day) async {
  await tapVisible(tester, find.byType(DateField).first);
  await tapVisible(tester, find.descendant(of: find.byType(DatePickerDialog), matching: find.text(day)));
  await tapVisible(tester, find.text('OK'));
}

void main() {
  for (final (theme, fixed, next) in [(ThemeMode.dark, false, '24,500'), (ThemeMode.light, true, '25,000')]) {
    testWidgets('Care completes work early on a narrow phone in ${theme.name}, fixed $fixed', (tester) async {
      final server = garage([oil(fixed: fixed)]), browser = FakeBrowser(tester);
      await launch(tester, server, at: '/care', size: const Size(320, 640), theme: theme, now: _now);
      await tapVisible(tester, find.text('Oil change'));
      expect(inSheet('Mark done'), findsNothing, reason: 'the schedule would end in silence');
      await tapVisible(tester, inSheet('Log this work'));
      expect(browser.address, '/care/maintenance?vehicle=x');
      expect(typed(tester, 'Work performed'), 'Oil change');
      expect(ticked(tester, 'Oil change'), isTrue);
      expect(tick('Needs last reading'), findsOneWidget);
      expect(find.text('Schedule the next one'), findsNothing, reason: 'this one goes on by itself');
      await tester.enterText(field('Odometer (optional) (km)'), '19,500');
      await tester.pumpAndSettle();
      expect(tick('Next due $next${_nbsp}km'), findsOneWidget);
      await tapVisible(tester, button('Save visit'));
      expect(browser.address, '/care', reason: 'today needs no question');
      expect(server.readings.single['completes'], {
        'done_on': '2026-12-29',
        'reminder_ids': [_oil],
      });
      expect(care(tester), [
        'Oil change',
        'On track · ${next == '24,500' ? '5,000' : '5,500'}${_nbsp}km left',
        '$next${_nbsp}km',
      ]);
      expect(server.reminders.single['id'], followingId(_oil));
      expect(find.text('Undo'), findsOneWidget);
      await tapVisible(tester, find.text('Undo'));
      expect(server.reminders.single['id'], _oil);
      expect(server.records, hasLength(1));
      expect(find.text('20,000${_nbsp}km'), findsOneWidget, reason: 'the reminder is back');
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Undo'), findsNothing);
    });
  }

  testWidgets('missing mileage waits offline, and a later correction moves it once', (tester) async {
    final server = garage([oil(every: 12)]), storage = FakeStorage();
    final browser = FakeBrowser(tester);
    final first = await launch(tester, server, at: '/care', storage: storage, now: _now);
    server.reachable = false;
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    expect(find.text('The distance counts once you add the odometer reading.'), findsOneWidget);
    expect(tick('Next due Dec 29, 2027'), findsOneWidget);
    await tapVisible(tester, button('Save visit'));
    const waiting = ['Oil change', 'On track · 365 days left', 'Dec 29, 2027', 'Not synced yet', 'Needs last reading'];
    expect(care(tester), waiting, reason: 'the reading from yesterday does not stand in');

    // Restart without the server. Nothing was moved twice, and only another entry can change it.
    final account = _saved;
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    await launch(tester, server, at: '/care', storage: storage, saved: account, now: _now);
    expect(care(tester), waiting);
    await tapVisible(tester, find.text('Oil change'));
    expect(find.textContaining('once the entry before it has synced'), findsOneWidget);
    for (final action in ['Snooze', 'Reschedule', 'Edit', 'Delete schedule', 'Pause']) {
      expect(inSheet(action), findsNothing, reason: action);
    }

    // The entry is still only here, so its reading can be added at once.
    await tapVisible(tester, inSheet('Add last reading'));
    await tester.enterText(field('Odometer (optional) (km)'), '19500');
    await tapVisible(tester, button('Save changes'));
    expect(find.byType(ReminderSheet), findsOneWidget, reason: 'back where it began');
    await browser.back();
    expect(care(tester), [
      'Oil change',
      'On track · 365 days left · 5,000${_nbsp}km left',
      '24,500${_nbsp}km or Dec 29, 2027',
      'Not synced yet',
    ]);

    // The first upload arrives although its answer is lost. The retry advances nothing.
    server
      ..reachable = true
      ..lostAnswers.add('POST maintenance');
    for (final online in [...page.onlineListeners]) {
      online();
    }
    await settle(tester);
    for (final online in [...page.onlineListeners]) {
      online();
    }
    await settle(tester);
    expect(server.readings, hasLength(2));
    expect(server.readings.first, server.readings.last);
    expect(server.records, hasLength(2));
    expect(server.reminders.single['id'], followingId(_oil));
    expect(care(tester), [
      'Oil change',
      'On track · 365 days left · 5,000${_nbsp}km left',
      '24,500${_nbsp}km or Dec 29, 2027',
    ]);
  });

  testWidgets('an expired cursor brings all of Care back and sends offline work once', (tester) async {
    final chain = reminder(_chain, 'Chain service', km: '21000.0', far: '1000.0', paused: '2026-12-20T07:05:00Z');
    final brakes = reminder('brakes', 'Brake pads', date: '2027-01-02');
    final wash = reminder('wash', 'Compare tire prices');
    final server = garage([oil(), chain, brakes, wash]), storage = FakeStorage();
    final first = await launch(tester, server, at: '/care', storage: storage, now: _now);
    expect(server.cursors, [null]);
    server.reachable = false;
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    await tester.enterText(field('Odometer (optional) (km)'), '19500');
    await tapVisible(tester, button('Save visit'));
    expect(find.text('Not synced yet'), findsOneWidget);

    // The server was restored meanwhile: it knows no position of this device. Another phone has
    // since renamed the plan and dropped the brake pads.
    server
      ..reminders = [oil(), chain, reminder('wash', 'Order tires')]
      ..changePages[null] = {'cursor': 'middle', 'more': true, 'records': <Map<String, Object?>>[]}
      ..changePages['middle'] = {'cursor': 'rebuilt'}
      ..changePages['rebuilt'] = {'cursor': 'rebuilt'}
      ..lostAnswers.add('POST maintenance')
      ..reachable = true;
    final account = _saved;
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    final second = await launch(tester, server, at: '/care', storage: storage, saved: account, now: _now);
    for (final online in [...page.onlineListeners]) {
      online();
    }
    await settle(tester);

    expect(server.readings, hasLength(2), reason: 'the first answer was lost');
    expect(server.readings.first, server.readings.last);
    expect(server.records, hasLength(2));
    expect(server.cursors.take(4), [null, 'page-1', null, 'middle']);
    expect(server.reminders.where((row) => row['title'] == 'Oil change').single['id'], followingId(_oil));
    void restored() {
      expect(find.text('Not synced yet'), findsNothing);
      expect(find.text('24,500${_nbsp}km'), findsOneWidget);
      expect(find.text('Chain service'), findsOneWidget);
      expect(find.text('Order tires'), findsOneWidget);
      expect(find.text('Compare tire prices'), findsNothing);
      expect(find.text('Brake pads'), findsNothing);
    }

    restored();
    // All of it is on the device, and another start sends nothing again.
    server.reachable = false;
    final again = _saved;
    await tester.pumpWidget(const SizedBox());
    second.dispose();
    await launch(tester, server, at: '/care', storage: storage, saved: again, now: _now);
    restored();
    expect(server.readings, hasLength(2));
  });

  testWidgets('a poll that starts over asks for vehicles and reminders whatever the journal says', (tester) async {
    final server = garage([oil()]);
    await launch(tester, server, at: '/care', now: _now);
    expect(find.text('Oil change'), findsOneWidget);
    // Restored to a moment before the schedule. Nothing in the journal mentions it.
    server
      ..reminders = []
      ..changePages[null] = {'cursor': 'rebuilt', 'vehicles_changed': false, 'reminders_changed': false}
      ..changePages['rebuilt'] = {'cursor': 'rebuilt'}
      ..requests.clear();
    await tester.pump(SyncController.pollInterval);
    await settle(tester);
    expect(server.cursors, [null, 'page-1', null]);
    expect(server.requests.where((request) => request.endsWith('/vehicles/')), hasLength(1));
    expect(find.text('Oil change'), findsNothing);
  });

  testWidgets('a synced visit without a reading is corrected after a question', (tester) async {
    final server = garage([oil(every: 12)]);
    FakeBrowser(tester);
    await launch(tester, server, at: '/care', now: _now);
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    await tapVisible(tester, button('Save visit'));
    expect(server.reminders.single['due_odometer'], isNull);
    await tester.pump(const Duration(seconds: 5));
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Add last reading'));
    expect(ticked(tester, 'Oil change'), isTrue);
    await tester.enterText(field('Odometer (optional) (km)'), '19500');
    await tapVisible(tester, button('Save changes'));
    expect(find.textContaining('also changes when Oil change is due next'), findsOneWidget);
    expect(server.reminders.single['due_odometer'], isNull, reason: 'not before it is confirmed');
    await tester.pump(kDoubleTapTimeout);
    await tapVisible(tester, button('Confirm and save'));
    expect((server.reminders.single['due_odometer']! as Map)['entered_value'], '24500');
    expect(server.reminders, hasLength(1));
    expect(find.descendant(of: find.byType(ReminderSheet), matching: find.text('24,500${_nbsp}km')), findsOneWidget);
  });

  testWidgets('an entry from an earlier day asks before it moves a schedule', (tester) async {
    final server = garage([oil()]), browser = FakeBrowser(tester);
    await launch(tester, server, at: '/care/maintenance', now: _now);
    await tester.enterText(field('Work performed'), ' oil CHANGE');
    await tester.enterText(field('Odometer (optional) (km)'), '19400');
    await tester.pumpAndSettle();
    expect(ticked(tester, 'Oil change'), isTrue, reason: 'the only one that fits');
    await pickDay(tester, '14');
    expect(ticked(tester, 'Oil change'), isFalse, reason: 'an old entry moves nothing by itself');
    expect(find.text('Schedule the next one'), findsOneWidget);
    await tapVisible(tester, tick('Oil change'));
    await tapVisible(tester, button('Save visit'));
    expect(find.text('This was on Dec 14, 2026. Saving it also moves Oil change to 24,400${_nbsp}km.'), findsOneWidget);
    expect(server.records, hasLength(1));
    // Another reading is another question.
    await tester.pump(kDoubleTapTimeout);
    await tester.enterText(field('Odometer (optional) (km)'), '19300');
    await tester.pumpAndSettle();
    await tapVisible(tester, button('Save visit'));
    expect(find.textContaining('to 24,300'), findsOneWidget);
    await tester.pump(kDoubleTapTimeout);
    await tapVisible(tester, button('Confirm and save'));
    expect(browser.address, '/care');
    expect((server.readings.single['completes']! as Map)['done_on'], '2026-12-14');
    expect(find.text('24,300${_nbsp}km'), findsOneWidget);
  });

  testWidgets('without a tick the same entry leaves the schedule alone', (tester) async {
    final server = garage([oil(), oil(title: 'Oil change')..['id'] = _chain]);
    await launch(tester, server, at: '/care/maintenance', now: _now);
    await tester.enterText(field('Work performed'), 'Oil change');
    await tester.pumpAndSettle();
    expect(tick('Oil change'), findsNWidgets(2));
    for (final row in tester.widgetList<TickRow>(tick('Oil change'))) {
      expect((row.value, row.hint), (false, '20,000${_nbsp}km'), reason: 'two that fit alike are ambiguous');
    }
    await tapVisible(tester, button('Save visit'));
    expect(server.readings.single, isNot(contains('completes')));
    expect(server.reminders, hasLength(2));
  });

  for (final (language, theme) in [('en', ThemeMode.light), ('id', ThemeMode.dark)]) {
    testWidgets('a renewal paid early keeps its date and counts once, in $language', (tester) async {
      final en = language == 'en';
      final server = garage([policy(title: en ? 'Pay insurance' : 'Bayar asuransi')]), browser = FakeBrowser(tester);
      await launch(
        tester,
        server,
        at: '/care',
        size: const Size(320, 700),
        now: _now,
        saved: {'language': language, 'theme': theme.name},
      );
      String amount(String text) => en ? text : text.replaceAll(',', '.');
      Future<void> costs(String total, {required bool paid}) async {
        await tapVisible(tester, button(en ? 'Stats' : 'Statistik'));
        await tapVisible(tester, find.text(en ? 'Costs' : 'Biaya').first);
        expect(find.textContaining(amount(total)), paid ? findsWidgets : findsNothing);
        await tapVisible(tester, button(en ? 'Care' : 'Perawatan').last);
      }

      await costs('1,250,000', paid: false);
      await tapVisible(tester, find.text(en ? 'Pay insurance' : 'Bayar asuransi'));
      expect(find.textContaining(amount('1,250,000')), findsOneWidget, reason: 'the usual amount');
      await tapVisible(tester, inSheet(en ? 'Log this payment' : 'Catat pembayaran ini'));
      expect(browser.address, '/care/expense?vehicle=x');
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, amount('1,250,000'));
      expect(find.text(en ? 'Insurance' : 'Asuransi'), findsWidgets);
      expect(find.text(en ? 'Completes' : 'Menyelesaikan'), findsOneWidget);
      expect(tick(en ? 'Next due Jan 15, 2028' : 'Berikutnya 15 Jan 2028'), findsOneWidget);
      expect(server.records, hasLength(1), reason: 'opening the form pays nothing');

      // The amount is only a suggestion, and Back keeps what was typed.
      await tester.enterText(find.byType(TextField).first, amount('1,300,000'));
      await settle(tester);
      await browser.back();
      await tapVisible(tester, find.text(en ? 'Pay insurance' : 'Bayar asuransi'));
      await tapVisible(tester, inSheet(en ? 'Log this payment' : 'Catat pembayaran ini'));
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, amount('1,300,000'));
      await tapVisible(tester, button(en ? 'Save expense' : 'Simpan pengeluaran'));
      expect(server.reminders.single['due_date'], '2028-01-15');
      expect(server.readings.single['total_amount'], '1300000');
      expect(find.text(en ? 'Jan 15, 2028' : '15 Jan 2028'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await costs('1,300,000', paid: true);
    });
  }

  testWidgets('Repeat offers the reminder and leaves it to its owner', (tester) async {
    final server = garage([policy()]), browser = FakeBrowser(tester);
    await launch(tester, server, at: '/care', now: _now);
    await tapVisible(tester, find.text('Pay insurance'));
    await tapVisible(tester, inSheet('Log this payment'));
    await tapVisible(tester, button('Save expense'));
    await tester.pump(const Duration(seconds: 5));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow).first);
    expect(find.text('Completed Pay insurance'), findsOneWidget);
    await tapVisible(tester, button('Repeat'));
    expect(ticked(tester, 'Pay insurance'), isFalse);
    await tapVisible(tester, button('Save expense'));
    expect(browser.address, '/history');
    expect(server.readings.last, isNot(contains('completes')));
    expect(server.reminders.single['due_date'], '2028-01-15', reason: 'still only one payment ahead');
  });

  testWidgets('everyday payments never push a fixed schedule ahead', (tester) async {
    // The place is paid until January 15, and somebody parks elsewhere.
    Map<String, Object?> place(String until) =>
        reminder(_policy, 'Parking space', date: until, every: 1, fixed: true, payment: {'category': 'parking'});
    final server = garage([place('2027-02-15')]);
    await launch(tester, server, at: '/care/expense', now: _now);
    expect(ticked(tester, 'Parking space'), isFalse, reason: 'this month is paid');
    await tester.enterText(find.byType(TextField).first, '5000');
    await tapVisible(tester, button('Save expense'));
    expect(server.reminders.single['due_date'], '2027-02-15');
    // Once its month has begun, the same payment is most likely the one.
    await tester.pumpWidget(const SizedBox());
    await launch(tester, garage([place('2027-01-29')]), at: '/care/expense', now: _now);
    expect(ticked(tester, 'Parking space'), isTrue);
  });

  test('a fixed distance is ahead until its interval begins', () {
    final distance = VehicleDistance.measure([
      Observation(id: 'r', at: _now, value: Decimal.fromInt(19500), unit: DistanceUnit.km),
    ]);
    bool ahead(String km, {bool fixed = true}) => startsLater(
      Reminder.fromJson(reminder(_oil, 'Oil change', km: km, far: '5000.0', fixed: fixed)),
      day: '2026-12-29',
      distance: distance,
    );
    expect([ahead('24500.0'), ahead('25000.0'), ahead('25000.0', fixed: false)], [false, true, false]);
  });

  testWidgets('an amount in another currency is not offered', (tester) async {
    await launch(
      tester,
      garage([policy(currency: 'USD')]),
      at: '/care',
      now: _now,
    );
    await tapVisible(tester, find.text('Pay insurance'));
    await tapVisible(tester, inSheet('Log this payment'));
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
  });

  testWidgets('a draft of something else is never overwritten', (tester) async {
    final server = garage([oil(), policy()]), browser = FakeBrowser(tester);
    await launch(tester, server, at: '/care/maintenance', now: _now);
    await tester.enterText(field('Work performed'), 'New tires');
    await settle(tester);
    await tapVisible(tester, iconButton(SignalIcons.close));
    expect(browser.address, '/care');
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    expect(find.text('Finish the existing draft for this vehicle first.'), findsOneWidget);
    expect(find.byType(ReminderSheet), findsOneWidget);
  });

  testWidgets('work another device had finished is kept and explained', (tester) async {
    final server = garage([oil()]), storage = FakeStorage();
    await launch(tester, server, at: '/care', storage: storage, now: _now);
    server.reachable = false;
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    await tester.enterText(field('Odometer (optional) (km)'), '19500');
    await tapVisible(tester, button('Save visit'));
    expect(find.text('24,500${_nbsp}km'), findsOneWidget, reason: 'as far as this device knows');
    // Meanwhile a phone in the workshop logged the same work at another reading.
    final next = {...oil(), 'id': followingId(_oil), 'due_odometer': reminder('n', 'n', km: '24600.0')['due_odometer']};
    server
      ..completed[_oil] = server.reminders.single
      ..reminders = [next]
      ..changePages['page-1'] = {'reminders_changed': true}
      ..reachable = true;
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(server.records, hasLength(2), reason: 'the entry itself is valid');
    expect(find.text('24,600${_nbsp}km'), findsOneWidget);
    expect(find.text('24,500${_nbsp}km'), findsNothing);
    await tapVisible(tester, button('History'));
    expect(find.text('Reminder already completed'), findsOneWidget);
    await tapVisible(tester, find.byType(RecordRow).first);
    expect(find.textContaining('This one didn’t move it again'), findsOneWidget);
    await tapVisible(tester, button('Delete record'));
    expect(find.textContaining('opens again'), findsNothing, reason: 'it had completed nothing');
  });

  testWidgets('deleting the entry says what happens to the reminder', (tester) async {
    final server = garage([oil()]);
    await launch(tester, server, at: '/care', now: _now);
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    await tapVisible(tester, button('Save visit'));
    await tester.pump(const Duration(seconds: 5));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow).first);
    await tapVisible(tester, button('Delete record'));
    expect(find.textContaining('Any reminder it completed opens again'), findsOneWidget);
    await tapVisible(tester, button('Delete permanently'));
    expect(server.reminders.single['id'], _oil);
    await tapVisible(tester, button('Care'));
    expect(find.text('20,000${_nbsp}km'), findsOneWidget);
  });

  testWidgets('a correction can take the completion back', (tester) async {
    final server = garage([oil()]);
    await launch(tester, server, at: '/care', now: _now);
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Log this work'));
    await tapVisible(tester, button('Save visit'));
    await tester.pump(const Duration(seconds: 5));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.byType(RecordRow).first);
    await tapVisible(tester, button('Edit record'));
    await tapVisible(tester, tick('Oil change'));
    await tapVisible(tester, button('Save changes'));
    expect(find.textContaining('opens Oil change again'), findsOneWidget);
    await tester.pump(kDoubleTapTimeout);
    await tapVisible(tester, button('Confirm and save'));
    expect(server.reminders.single['id'], _oil);
    expect(server.records.first['completes'], isNull);
  });

  testWidgets('one visit completes several tasks, and a one-off just closes', (tester) async {
    final server = garage([oil(), reminder(_chain, 'Clean the chain')]);
    await launch(tester, server, at: '/care/maintenance', now: _now);
    await tester.enterText(field('Work performed'), 'Oil change');
    await tapVisible(tester, find.byType(Disclosure));
    await tapVisible(tester, button('Add task'));
    await tester.enterText(field('Task'), 'clean the chain');
    await tester.pumpAndSettle();
    expect((ticked(tester, 'Oil change'), ticked(tester, 'Clean the chain')), (true, true));
    expect(tick('Closes this reminder'), findsOneWidget);
    await tapVisible(tester, button('Save visit'));
    expect((server.readings.single['completes']! as Map)['reminder_ids'], unorderedEquals([_oil, _chain]));
    expect(care(tester).first, 'Oil change');
    expect(find.text('Clean the chain'), findsNothing);
  });

  testWidgets('a recurring payment is set up in Care, with a fixed date by itself', (tester) async {
    final server = garage(
      [],
      records: [
        {
          ...readingRecord('paid', at: local(12, 10, 8, 20)),
          'record_type': 'expense',
          'reading': null,
          'total_amount': '90000.000',
          'currency': 'IDR',
          'expense': {'category': 'parking', 'label': 'Station'},
        },
      ],
    );
    await launch(tester, server, at: '/care/new-reminder', size: const Size(320, 700), now: _now);
    await tapVisible(tester, button('Payment'));
    expect(typed(tester, 'What needs doing?'), 'Insurance');
    await tester.enterText(field('Usual amount (optional) (IDR)'), '1,250,000.1234');
    await tapVisible(tester, button('Repeats'));
    expect(find.text('Renewals keep their date, even when you pay early.'), findsOneWidget);
    expect(field('Repeat by distance (optional) (km)'), findsNothing);
    await tester.enterText(field('Repeat by time (optional)'), '12');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byType(DateField));
    await tapVisible(tester, find.text('OK'));
    await tapVisible(tester, button('Save reminder'));
    expect(find.textContaining('up to 14 whole digits'), findsOneWidget);
    expect(server.reminders, isEmpty);
    await tester.enterText(field('Usual amount (optional) (IDR)'), '1,250,000');
    await tapVisible(tester, button('Save reminder'));
    final sent = server.bodies['reminder']! as Map<String, Object?>;
    expect(sent['payment'], {'category': 'insurance', 'label': '', 'total_amount': '1250000', 'currency': 'IDR'});
    expect((sent['repeat']! as Map)['fixed'], isTrue);
    expect((sent['title'], sent['due_date']), ('Insurance', '2026-12-29'));

    // From a payment in History, which is no renewal and counts from the day it was paid.
    await tester.pump(const Duration(seconds: 5));
    await tapVisible(tester, button('History'));
    await tapVisible(tester, find.textContaining('Station'));
    await tapVisible(tester, button('Schedule next time'));
    expect(typed(tester, 'What needs doing?'), 'Parking · Station');
    expect(typed(tester, 'Usual amount (optional) (IDR)'), '90,000');
    await tester.enterText(field('Repeat by time (optional)'), '1');
    await tester.pumpAndSettle();
    expect(find.text('Jan 10, 2027'), findsOneWidget);
    await tapVisible(tester, button('Save reminder'));
    final next = server.bodies['reminder']! as Map<String, Object?>;
    expect((next['repeat']! as Map)['fixed'], isFalse);
    expect(server.reminders.last['due_date'], '2027-01-10');
    expect(server.records, hasLength(2), reason: 'planning pays nothing');
  });

  group('on the device', () {
    late FakeStorage storage;
    late LocalStore store;
    const garageId = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
    setUp(() => store = LocalStore((storage = FakeStorage()).open, _account));
    tearDown(() => store.close());

    LocalRecord record(String id, List<String> completes, {String day = '2026-12-29', int order = 0}) => LocalRecord(
      garageId: garageId,
      clientId: id,
      vehicleId: 'x',
      recordType: 'maintenance',
      occurredAt: DateTime.parse('${day}T07:00:00Z'),
      description: 'Work',
      notes: '',
      currency: '',
      maintenanceJson: '{"category":"service","workshop":"","tags":[],"items":[]}',
      completesJson:
          '{"done_on":"$day","reminders":[${completes.map((id) => '{"reminder_id":"$id","title":"t","outcome":"completed"}').join(',')}]}',
      meterChange: MeterChange.none,
      syncStatus: SyncStatus.pending,
      attempts: 0,
      createdLocalAt: DateTime.utc(2026, 12, 29, 0, order),
    );
    List<ToDo> after(List<LocalRecord> records, {String? except}) => afterRecords(
      [Reminder.fromJson(reminder(_chain, 'Clean the chain', date: '2026-12-15', every: 1, period: 'week'))],
      records,
      (_) => VehicleDistance.measure(const []),
      except: except,
    );

    test('two entries in a row complete one occurrence after the other', () {
      final first = record('a', [_chain], day: '2026-12-15'), next = followingId(_chain);
      final second = record('b', [next], day: '2026-12-22', order: 1);
      final both = after([second, first]);
      expect((both.single.reminder.id, both.single.reminder.dueDate), (followingId(next), '2026-12-29'));
      // The same occurrence twice moves once, in the order in which they go out.
      final twice = after([
        record('c', [_chain], day: '2026-12-20', order: 2),
        first,
      ]);
      expect(twice.single.reminder.dueDate, '2026-12-22');
      // What is refused, or is being edited, counts for nothing.
      expect(after([first.copyWith(syncStatus: SyncStatus.failed)]).single.provisional, isFalse);
      expect(after([first], except: 'a').single.reminder.id, _chain);
      expect(completedBefore(next, [second, first])?.clientId, 'a');
    });

    test('another vehicle takes the entry without its reminders', () async {
      await store.write((database) => database.into(database.localRecords).insert(record('a', [_chain])));
      final [row] = await store.waiting(refused: true);
      expect(row.completes?.reminders.single.reminderId, _chain);
      await store.endAttempt(row, 'vehicle_archived', refused: true);
      final [refused] = await store.waiting(refused: true);
      final attachments = AttachmentStore(store, storage.openFiles(_account), budget: 1000);
      await attachments.reassignRefusedRecord(refused, 'a');
      final [moved] = await store.waiting(refused: true);
      expect((moved.vehicleId, moved.completesJson), ('a', null));
    });
  });
}
