import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/design/page_body.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/api/generated/odometrix_api.dart' show Reminder;
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/care/domain/reminders.dart';
import 'package:odometrix/features/care/presentation/care_screen.dart';
import 'package:odometrix/features/care/presentation/reminder_sheet.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';

import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);

Finder button(String text) => find.widgetWithText(TextButton, text);
Finder field(String text) =>
    find.descendant(of: find.widgetWithText(LabelledField, text), matching: find.byType(TextField));
Finder inSheet(String text) => find.descendant(of: find.byType(ReminderSheet), matching: button(text));

/// Everything Care says, from top to bottom.
List<String> shown(WidgetTester tester) => [
  for (final text in find.descendant(of: find.byType(CareScreen), matching: find.byType(Text)).evaluate())
    (text.widget as Text).data!,
];

FakeServer garage() =>
    FakeServer(
        signedIn: true,
        vehicles: [avanza, xsr, vario],
        records: [
          readingRecord('r', at: local(12, 14, 8, 20), value: '18742.0'),
          {
            ...readingRecord('n', at: local(12, 20, 8, 20), notes: 'Front brake squeals\nOnly in the rain'),
            'record_type': 'note',
            'reading': null,
            'note': {'tags': <String>[], 'related_id': null},
          },
        ],
      )
      ..reminders = [
        reminder('plan', 'Look into the squeal'),
        reminder('later', 'Emissions test', vehicle: 'a', date: '2027-02-12'),
        reminder('soon', 'Oil change', date: '2027-03-01', km: '18800.0', notes: 'Keep the filter'),
        reminder('over', 'Renew registration', vehicle: 'a', date: '2026-12-22'),
        reminder('gone', 'Old work', vehicle: 'v', date: '2026-12-01'),
      ];

void main() {
  testWidgets('groups follow urgency, for all vehicles or the chosen one', (tester) async {
    await launch(tester, garage(), at: '/care', now: _now);
    expect(shown(tester), [
      'Care',
      'Add reminder',
      'Needs attention · 2',
      'Renew registration',
      'Overdue · 7 days ago',
      'Dec 22, 2026 · Avanza',
      'Oil change',
      'Due soon · 58\u00a0km left',
      '18,800\u00a0km or Mar 1, 2027 · XSR 155',
      'Upcoming · 1',
      'Emissions test',
      'On track · 45 days left',
      'Feb 12, 2027 · Avanza',
      'Planned · 1',
      'Look into the squeal',
      'No due date',
      'XSR 155',
    ]);
    await tapVisible(tester, button('All vehicles'));
    await tapVisible(tester, find.widgetWithText(ActionRow, 'XSR 155').last);
    expect(find.text('Oil change'), findsOneWidget);
    expect(find.text('Look into the squeal'), findsOneWidget);
    expect(find.text('Renew registration'), findsNothing);
  });

  testWidgets('an archived vehicle takes its reminders along, and brings them back', (tester) async {
    final server = garage();
    await launch(tester, server, at: '/vehicles/v', now: _now);
    await tapVisible(tester, button('Care'));
    expect(find.text('Renew registration'), findsOneWidget);
    expect(find.text('Old work'), findsNothing);
    // On another device, while this one still has its copy.
    server.vehicles = [
      for (final row in server.vehicles) {...row, 'archived_at': row['id'] == 'a' ? '2026-12-29T03:00:00Z' : null},
    ];
    server.changePages['page-${server.cursors.length}'] = {'vehicles_changed': true, 'reminders_changed': true};
    await tester.pump(SyncController.pollInterval);
    await settle(tester);
    expect(find.text('Renew registration'), findsNothing);
    expect(find.text('Oil change'), findsOneWidget);
    expect(find.text('Old work'), findsOneWidget, reason: 'its vehicle was restored');
  });

  testWidgets('done closes a reminder and touches neither history nor spending', (tester) async {
    final server = garage(), before = [...server.records], browser = FakeBrowser(tester);
    await launch(tester, server, at: '/care', now: _now);
    await tapVisible(tester, find.text('Oil change'));
    expect(browser.address, '/care/reminder?reminder=soon');
    expect(find.text('Keep the filter'), findsOneWidget);
    await tapVisible(tester, inSheet('Mark done'));
    expect(server.finished, isEmpty, reason: 'it asks first');
    expect(find.textContaining('Nothing is added to History or spending'), findsOneWidget);
    await tapVisible(tester, inSheet('Mark done'));
    expect(browser.address, '/care');
    expect(server.finished, ['soon']);
    expect(find.text('Oil change'), findsNothing);
    expect(server.records, before);
    expect(server.readings, isEmpty);
    expect(server.requests.where((r) => r.startsWith('POST')), [
      'POST /api/v1/garages/3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002/reminders/soon/complete/',
    ]);
    await tapVisible(tester, button('Stats'));
    await tapVisible(tester, find.text('Costs').first);
    expect(find.text('No recorded amounts in this period.'), findsOneWidget);
  });

  testWidgets('done closes the sheet even when a sync noticed first', (tester) async {
    final server = garage(), browser = FakeBrowser(tester);
    final container = await launch(tester, server, at: '/care', now: _now);
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Mark done'));
    final answer = server.gate = Completer<void>();
    await tapVisible(tester, inSheet('Mark done'));
    // The server is done with it, and the list arrives before that answer.
    final row = server.reminders[2];
    server
      ..gate = null
      ..reminders = [...server.reminders.where((other) => other != row)]
      ..refusals['POST complete'] = (200, {...row, 'completed_at': '2026-12-29T07:05:00Z', 'version': 2});
    unawaited(container.read(remindersProvider(server.user['id']! as String).notifier).refresh());
    await settle(tester);
    expect(find.textContaining('This reminder is gone'), findsOneWidget);
    answer.complete();
    await settle(tester);
    expect(browser.address, '/care');
    expect(find.byType(ReminderSheet), findsNothing);
  });

  testWidgets('snoozing leaves the date and distance, rescheduling moves them', (tester) async {
    final server = garage();
    await launch(tester, server, at: '/care/reminder?reminder=soon', now: _now);
    final before = server.reminders[2];
    await tapVisible(tester, inSheet('Snooze'));
    await tapVisible(tester, inSheet('In a week'));
    var row = server.reminders[2];
    expect(row['snoozed_until'], '2027-01-05');
    expect((row['due_date'], row['due_odometer']), (before['due_date'], before['due_odometer']));
    expect(find.text('Snoozed until Jan 5, 2027'), findsWidgets);
    expect(find.text('Due soon · 58\u00a0km left'), findsWidgets);
    await tapVisible(tester, inSheet('Snooze'));
    await tapVisible(tester, inSheet('End snooze'));
    expect(server.reminders[2]['snoozed_until'], isNull);

    await tapVisible(tester, inSheet('Reschedule'));
    expect(field('What needs doing?'), findsNothing);
    expect(tester.widget<TextField>(field('Due at odometer (optional) (km)')).controller!.text, '18,800');
    await tester.enterText(field('Due at odometer (optional) (km)'), '19.000,55');
    await tapVisible(tester, button('Save changes'));
    expect(find.textContaining('Enter a number'), findsOneWidget);
    await tester.enterText(field('Due at odometer (optional) (km)'), '20,000');
    await tapVisible(tester, button('Save changes'));
    row = server.reminders[2];
    expect((row['due_odometer']! as Map)['entered_value'], '20000');
    expect((row['title'], row['notes'], row['due_date']), ('Oil change', 'Keep the filter', '2027-03-01'));
  });

  testWidgets('planned work has nothing to snooze, and a date schedules it', (tester) async {
    final server = garage();
    await launch(tester, server, at: '/care/reminder?reminder=plan', now: _now);
    expect(inSheet('Snooze'), findsNothing);
    await tapVisible(tester, inSheet('Schedule'));
    await tapVisible(tester, find.byType(DateField));
    await tapVisible(tester, find.text('OK'));
    await tapVisible(tester, button('Save changes'));
    expect(server.reminders.first['due_date'], '2026-12-29');
    await tapVisible(tester, inSheet('Delete reminder'));
    await tapVisible(tester, inSheet('Delete reminder'));
    expect(server.reminders.map((row) => row['id']), isNot(contains('plan')));
  });

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('a note becomes planned work on a narrow phone in ${theme.name}', (tester) async {
      final server = garage(), browser = FakeBrowser(tester);
      await launch(tester, server, size: const Size(320, 640), theme: theme, at: '/history', now: _now);
      await tapVisible(tester, find.textContaining('Front brake squeals').first);
      await tapVisible(tester, button('Create reminder'));
      expect(browser.address, '/history/new-reminder?note=n');
      expect(tester.widget<TextField>(field('What needs doing?')).controller!.text, 'Front brake squeals');
      await tapVisible(tester, button('Save reminder'));
      final saved = server.reminders.last;
      expect(saved['vehicle_id'], 'x');
      expect(saved['notes'], 'Front brake squeals\nOnly in the rain');
      expect((saved['due_date'], saved['due_odometer']), (null, null));
      expect(browser.address, startsWith('/history/record'), reason: 'back where it began');
      expect(server.records, hasLength(2));
    });
  }

  testWidgets('a lost answer leaves one reminder, with what the form says in the end', (tester) async {
    final server = garage()..reminders = [];
    await launch(tester, server, at: '/care/new-reminder', now: _now);
    await tapVisible(tester, button('Save reminder'));
    expect(find.text('Say what needs doing.'), findsOneWidget);
    server.lostAnswers.add('POST reminder');
    await tester.enterText(field('What needs doing?'), 'Tires');
    await tapVisible(tester, button('Save reminder'));
    expect(find.textContaining('needs a connection'), findsOneWidget);
    await tester.enterText(field('What needs doing?'), 'Front tires');
    await tapVisible(tester, button('Save reminder'));
    expect(server.reminders.map((row) => row['title']), ['Front tires']);
    expect(find.text('Front tires'), findsOneWidget);
    expect(find.text('Saved in Care'), findsOneWidget);
    await tapVisible(tester, button('Add reminder'));
    expect(find.text('Saved in Care'), findsNothing, reason: 'it would cover the save button');
  });

  testWidgets('a change on another device is shown before anything is overwritten', (tester) async {
    final server = garage();
    await launch(tester, server, at: '/care/reminder?reminder=soon', now: _now);
    server.reminders = [
      for (final row in server.reminders)
        if (row['id'] == 'soon') {...row, 'title': 'Oil and filter', 'version': 2} else row,
    ];
    await tapVisible(tester, inSheet('Mark done'));
    await tapVisible(tester, inSheet('Mark done'));
    expect(server.finished, isEmpty);
    expect(find.textContaining('changed on another device'), findsOneWidget);
    expect(find.text('Oil and filter'), findsWidgets);
    await tapVisible(tester, inSheet('Mark done'));
    expect(server.finished, ['soon']);
  });

  testWidgets('Care reads without the server, and changes nothing there', (tester) async {
    final server = garage(), storage = FakeStorage();
    final first = await launch(tester, server, at: '/care', storage: storage, now: _now);
    final account = {'account': page.savedPreferences['account']!};
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    server.reachable = false;
    await launch(tester, server, at: '/care', storage: storage, saved: account, now: _now.add(const Duration(days: 1)));
    expect(find.text('Overdue · 8 days ago'), findsOneWidget, reason: 'today moves on without the server');
    expect(find.text('Old work'), findsNothing);
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Snooze'));
    await tapVisible(tester, inSheet('Tomorrow'));
    expect(find.textContaining('needs a connection'), findsOneWidget);
    expect(find.textContaining('Snoozed'), findsNothing);
    expect(storage.rows(), hasLength(2), reason: 'nothing waits to be sent');
  });

  testWidgets('reminders that never arrived are not called nothing', (tester) async {
    final server = garage(), storage = FakeStorage();
    final first = await launch(tester, server, storage: storage, now: _now);
    final account = {'account': page.savedPreferences['account']!};
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    // As an earlier version left it, before reminders existed.
    storage.databases.values.single.execute("DELETE FROM local_meta WHERE name = 'reminders'");
    server.reachable = false;
    await launch(tester, server, at: '/care', storage: storage, saved: account, now: _now);
    expect(find.textContaining('aren’t on this device yet'), findsOneWidget);
    expect(find.text('Nothing scheduled'), findsNothing);
    server.reachable = true;
    await tester.pump(SyncController.firstRetry);
    await settle(tester);
    expect(find.text('Oil change'), findsOneWidget);
  });

  testWidgets('another device’s reminder arrives with the feed', (tester) async {
    final server = garage()..reminders = [];
    await launch(tester, server, at: '/care', now: _now);
    expect(find.text('Nothing scheduled'), findsOneWidget);
    server
      ..reminders = [reminder('new', 'Pay insurance', date: '2026-12-29')]
      ..changePages['page-${server.cursors.length}'] = {'reminders_changed': true};
    await tester.pump(SyncController.pollInterval);
    await settle(tester);
    expect(find.text('Due · Today'), findsOneWidget);
  });

  testWidgets('a viewer reads and cannot change', (tester) async {
    final server = garage();
    server.garage = {...server.garage, 'role': 'viewer'};
    await launch(tester, server, at: '/care', now: _now);
    expect(button('Add reminder'), findsNothing);
    await tapVisible(tester, find.text('Oil change'));
    expect(find.text('Keep the filter'), findsOneWidget);
    expect(find.descendant(of: find.byType(ReminderSheet), matching: find.byType(ActionButton)), findsNothing);
    await tapVisible(tester, iconButton(SignalIcons.close));
    expect(find.byType(ReminderSheet), findsNothing);
  });

  test('the copy is replaceable, never pending work, and belongs to one garage', () async {
    final store = LocalStore(FakeStorage().open, 'sari');
    addTearDown(store.close);
    expect(await store.reminders('g'), isNull);
    await store.keepReminders('g', []);
    expect(await store.reminders('g'), isEmpty);
    await store.keepReminders('g', [Reminder.fromJson(reminder('1', 'Oil', date: '2027-01-01'))]);
    expect((await store.reminders('g'))!.single.title, 'Oil');
    expect(await store.reminders('other'), isNull);
    expect((await store.pendingWork()).isEmpty, isTrue);
    await store.clearCopies();
    expect(await store.reminders('g'), isNull);
  });
}
