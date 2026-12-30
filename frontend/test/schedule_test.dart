import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/design/page_body.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/capture/presentation/maintenance_fields.dart';
import 'package:odometrix/features/care/presentation/reminder_sheet.dart';

import 'care_test.dart' show button, field, inSheet, shown;
import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);

Map<String, Object?> visit(
  String id,
  String work, {
  required String at,
  String? value,
  List<String> tasks = const [],
}) => {
  ...readingRecord(id, at: at, value: value ?? '0'),
  'record_type': 'maintenance',
  'description': work,
  if (value == null) 'reading': null,
  'maintenance': {
    'category': 'service',
    'workshop': '',
    'tags': <String>[],
    'items': [
      for (final task in tasks) {'description': task, 'amount': null},
    ],
  },
};

FakeServer garage({List<Map<String, Object?>> reminders = const []}) => FakeServer(
  signedIn: true,
  vehicles: [xsr],
  records: [
    readingRecord('r', at: local(12, 20, 8, 20), value: '19600.0'),
    visit('oil', 'Oil change', at: local(12, 14, 8, 20), value: '19500.0'),
    visit('chain', 'Chain service', at: local(11, 2, 8, 20)),
    visit('big', 'Big service', at: local(10, 5, 8, 20), value: '17000.0', tasks: ['Spark plugs', 'Coolant']),
  ],
)..reminders = [...reminders];

Map<String, Object?> sent(FakeServer server) => server.bodies['reminder']! as Map<String, Object?>;
String typed(WidgetTester tester, String label) => tester.widget<TextField>(field(label)).controller!.text;
Finder value(String text) => find.descendant(of: find.byType(DateField), matching: find.text(text));

void main() {
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('Care schedules from the last visit on a narrow phone in ${theme.name}', (tester) async {
      final server = garage(), browser = FakeBrowser(tester);
      await launch(tester, server, size: const Size(320, 640), theme: theme, at: '/care', now: _now);
      await tapVisible(tester, button('Add reminder'));
      await tester.enterText(field('What needs doing?'), 'oil change ');
      await tapVisible(tester, button('Repeats'));
      // The visit is found whatever its case, and says when and at what distance.
      expect(value('Dec 14, 2026'), findsOneWidget);
      expect(find.text('From your visit on Dec 14, 2026'), findsOneWidget);
      expect(field('Odometer then (optional) (km)'), findsNothing, reason: 'nothing repeats by distance yet');
      await tester.enterText(field('Repeat by time (optional)'), '12');
      await tester.enterText(field('Repeat by distance (optional) (km)'), '5,000');
      await tester.pumpAndSettle();
      expect(typed(tester, 'Odometer then (optional) (km)'), '19,500');
      expect(find.text('24,500\u00a0km or Dec 14, 2027'), findsOneWidget);
      await tapVisible(tester, button('Save reminder'));
      expect(browser.address, '/care');
      expect(sent(server)['repeat'], {
        'every': 12,
        'period': 'month',
        'distance': {'entered_value': '5000', 'entered_unit': 'km'},
        'fixed': false,
      });
      final last = sent(server)['last_done']! as Map<String, Object?>;
      expect(last['date'], '2026-12-14');
      expect(last['at'], DateTime.parse(local(12, 14, 8, 20)).toUtc().toIso8601String());
      expect(sent(server).keys, isNot(contains('due_date')));
      expect(find.text('24,500\u00a0km or Dec 14, 2027 · XSR 155'), findsNothing, reason: 'one vehicle needs no name');
      expect(find.text('24,500\u00a0km or Dec 14, 2027'), findsOneWidget);
      expect(find.textContaining('On track'), findsOneWidget);
      expect(server.records, hasLength(4), reason: 'no visit was made up');
    });
  }

  testWidgets('a known next target needs no past, and settings go along', (tester) async {
    final server = garage();
    await launch(tester, server, at: '/care/new-reminder', now: _now);
    await tester.enterText(field('What needs doing?'), 'Pay insurance');
    await tapVisible(tester, button('Repeats'));
    await tapVisible(tester, button('Save reminder'));
    expect(find.text('Say how often it repeats, by time or by distance.'), findsOneWidget);
    for (final wrong in ['0', '1000', '1.5', 'x']) {
      await tester.enterText(field('Repeat by time (optional)'), wrong);
      await tapVisible(tester, button('Save reminder'));
      expect(find.text('Enter a whole number from 1 to 999.'), findsOneWidget, reason: wrong);
    }
    await tester.enterText(field('Repeat by time (optional)'), '1');
    await tapVisible(tester, find.text('months'));
    await tapVisible(tester, find.text('years').last);
    await tapVisible(tester, button('Save reminder'));
    expect(find.text('Add the next date or odometer reading.'), findsOneWidget);
    expect(server.reminders, isEmpty);
    expect(find.text('Next due at odometer (optional) (km)'), findsNothing, reason: 'it repeats by time only');
    await tapVisible(tester, find.byType(DateField));
    await tapVisible(tester, find.text('OK'));

    await tapVisible(tester, find.byType(Disclosure));
    expect(find.text('Leave empty for automatic: 30 days before.'), findsOneWidget);
    await tester.enterText(field('Repeat by distance (optional) (km)'), '3000');
    await tester.pumpAndSettle();
    expect(find.text('Leave empty for automatic: 30 days and 300\u00a0km before.'), findsOneWidget);
    await tester.enterText(field('Repeat by distance (optional) (km)'), '');
    await tapVisible(tester, button('When it was due'));
    await tester.enterText(field('Warn before the date (days)'), '45');
    await tester.enterText(field('Warn before the distance (km)'), '-');
    await tapVisible(tester, button('Save reminder'));
    expect(server.reminders, isEmpty);
    await tester.enterText(field('Warn before the distance (km)'), '');
    await tapVisible(tester, button('Save reminder'));
    expect(
      sent(server)
        ..remove('client_id')
        ..remove('vehicle_id'),
      {
        'title': 'Pay insurance',
        'notes': '',
        'due_date': '2026-12-29',
        'repeat': {'every': 1, 'period': 'year', 'fixed': true},
        'warn_days': 45,
      },
    );
    expect(find.text('Due · Today'), findsOneWidget);
  });

  testWidgets('a past visit without a reading leaves the distance waiting', (tester) async {
    final server = garage(), browser = FakeBrowser(tester);
    await launch(tester, server, at: '/history', now: _now);
    await tapVisible(tester, find.textContaining('Chain service').first);
    await tapVisible(tester, button('Schedule next time'));
    expect(browser.address, '/history/new-reminder?visit=chain');
    expect(typed(tester, 'What needs doing?'), 'Chain service');
    await tester.enterText(field('Repeat by distance (optional) (km)'), '1000');
    await tester.pumpAndSettle();
    expect(typed(tester, 'Odometer then (optional) (km)'), '', reason: 'a nearby reading is not this one');
    expect(find.textContaining('The distance counts once you add'), findsOneWidget);
    await tapVisible(tester, button('Save reminder'));
    expect(browser.address, startsWith('/history/record'), reason: 'back where it began');
    expect(server.reminders.single['due_odometer'], isNull);
    await tapVisible(tester, iconButton(SignalIcons.close));
    await tapVisible(tester, button('Care'));
    expect(shown(tester), containsAllInOrder(['Upcoming · 1', 'Chain service', 'On track', 'Needs last reading']));

    // Its owner can rename it while it waits, and give the number later.
    await tapVisible(tester, find.text('Chain service'));
    expect(inSheet('Snooze'), findsNothing);
    await tapVisible(tester, inSheet('Edit'));
    await tester.enterText(field('What needs doing?'), 'Clean the chain');
    await tapVisible(tester, button('Save changes'));
    expect(server.reminders.single['title'], 'Clean the chain');
    await tapVisible(tester, inSheet('Reschedule'));
    await tester.enterText(field('Next due at odometer (optional) (km)'), '19700');
    await tapVisible(tester, button('Save changes'));
    expect(find.text('Due soon · 100\u00a0km left'), findsWidgets);
  });

  testWidgets('a visit with several tasks asks which one repeats', (tester) async {
    await launch(tester, garage(), at: '/history/new-reminder?visit=big', now: _now);
    final choices = find.descendant(of: find.byType(TaskChoices), matching: find.byType(Text));
    expect(
      [for (final text in choices.evaluate()) (text.widget as Text).data],
      ['Big service', 'Spark plugs', 'Coolant'],
    );
    await tapVisible(tester, find.descendant(of: find.byType(TaskChoices), matching: find.text('Coolant')));
    expect(typed(tester, 'What needs doing?'), 'Coolant');
    expect(value('Oct 5, 2026'), findsOneWidget);
  });

  Future<(FakeServer, FakeBrowser, FakeStorage)> logOfflineVisit(WidgetTester tester) async {
    final server = garage(), browser = FakeBrowser(tester), storage = FakeStorage();
    await launch(tester, server, at: '/care', storage: storage, now: _now);
    await tapVisible(tester, button('Add').first);
    await tapVisible(tester, find.widgetWithText(ActionRow, 'Maintenance').last);
    await tester.enterText(field('Work performed'), 'Brake fluid');
    await tester.enterText(field('Odometer (optional) (km)'), '19,650');
    await tapVisible(tester, find.byType(TickRow));
    server.reachable = false;
    await tapVisible(tester, button('Save visit'));
    expect(browser.address, startsWith('/care/new-reminder?visit='));
    expect(find.textContaining('Visit saved'), findsOneWidget);
    expect(storage.rows(), hasLength(5), reason: 'the visit is safe before anything else');
    expect(typed(tester, 'What needs doing?'), 'Brake fluid');
    return (server, browser, storage);
  }

  testWidgets('Undo removes the new visit before scheduling', (tester) async {
    final (server, _, storage) = await logOfflineVisit(tester);
    await tapVisible(tester, find.text('Undo'));
    expect(storage.rows(), hasLength(4));
    expect(field('What needs doing?'), findsNothing);
    expect(button('Save reminder'), findsNothing);
    expect(server.reminders, isEmpty);
  });

  testWidgets('a visit logged offline goes on to its schedule', (tester) async {
    final (server, browser, _) = await logOfflineVisit(tester);
    await tester.enterText(field('Repeat by distance (optional) (km)'), '10000');
    await tester.pumpAndSettle();
    expect(find.text('29,650\u00a0km'), findsOneWidget);
    await tapVisible(tester, button('Save reminder'));
    expect(find.textContaining('needs a connection'), findsOneWidget);
    server.reachable = true;
    await tapVisible(tester, button('Save reminder'));
    expect(browser.address, '/care');
    expect(server.reminders.single['title'], 'Brake fluid');
    expect(find.text('29,650\u00a0km'), findsOneWidget);
    await tapVisible(tester, button('Add').first);
    await tapVisible(tester, find.widgetWithText(ActionRow, 'Maintenance').last);
    expect(tester.widget<TickRow>(find.byType(TickRow)).value, isFalse, reason: 'the draft is done');
  });

  testWidgets('pausing keeps the target and quiets it, even offline', (tester) async {
    final server = garage(
      reminders: [reminder('oil', 'Oil change', date: '2026-12-22', km: '19650.0', every: 12, far: '5000.0')],
    );
    final storage = FakeStorage();
    final first = await launch(tester, server, at: '/care', storage: storage, now: _now);
    expect(find.text('Needs attention · 1'), findsOneWidget);
    await tapVisible(tester, find.text('Oil change'));
    expect(find.text('Every 12 months or 5,000\u00a0km'), findsOneWidget);
    expect(inSheet('Mark done'), findsNothing, reason: 'the schedule would lose its next one');
    final before = server.reminders.single;
    await tapVisible(tester, inSheet('Pause'));
    expect(inSheet('Snooze'), findsNothing);
    final paused = server.reminders.single;
    expect((paused['due_date'], paused['due_odometer']), (before['due_date'], before['due_odometer']));

    final account = {'account': page.savedPreferences['account']!};
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    server.reachable = false;
    await launch(tester, server, at: '/care', storage: storage, saved: account, now: _now);
    expect(shown(tester).skip(2), ['Paused · 1', 'Oil change', 'Paused', '19,650\u00a0km or Dec 22, 2026']);
    await tapVisible(tester, find.text('Oil change'));
    await tapVisible(tester, inSheet('Resume'));
    expect(find.textContaining('needs a connection'), findsOneWidget);
    expect(find.text('Paused · 1'), findsOneWidget);
    server.reachable = true;
    await tapVisible(tester, inSheet('Resume'));
    expect(find.text('Overdue · 7 days ago'), findsWidgets, reason: 'the date passed meanwhile');
  });

  testWidgets('rescheduling moves only the next one', (tester) async {
    final server = garage(
      reminders: [
        reminder(
          'oil',
          'Oil change',
          date: '2027-01-15',
          km: '20000.0',
          every: 12,
          far: '5000.0',
          fixed: true,
          warnDays: 9,
          warnKm: '50.0',
          notes: 'Keep the filter',
        ),
      ],
    );
    await launch(tester, server, at: '/care/reminder?reminder=oil', now: _now);
    expect(find.text('9 days and 50\u00a0km before'), findsOneWidget);
    await tapVisible(tester, inSheet('Reschedule'));
    expect(field('Repeat by time (optional)'), findsNothing);
    expect(typed(tester, 'Next due at odometer (optional) (km)'), '20,000');
    await tester.enterText(field('Next due at odometer (optional) (km)'), '21,000');
    await tapVisible(tester, button('Save changes'));
    expect(sent(server), {
      'title': 'Oil change',
      'notes': 'Keep the filter',
      'due_date': '2027-01-15',
      'due_odometer': {'entered_value': '21000', 'entered_unit': 'km'},
      'repeat': {
        'every': 12,
        'period': 'month',
        'distance': {'entered_value': '5000', 'entered_unit': 'km'},
        'fixed': true,
      },
      'warn_days': 9,
      'warn_distance': {'entered_value': '50', 'entered_unit': 'km'},
    });
    // Or count again from the visit that History knows.
    await tapVisible(tester, inSheet('Reschedule'));
    await tapVisible(tester, button('From last time'));
    expect(find.text('24,500\u00a0km or Dec 14, 2027'), findsOneWidget);
    await tapVisible(tester, button('Save changes'));
    expect(server.reminders.single['due_date'], '2027-12-14');
  });

  testWidgets('a schedule can become something to do once', (tester) async {
    final server = garage(reminders: [reminder('oil', 'Oil change', date: '2027-01-15', every: 12)]);
    await launch(tester, server, at: '/care/edit?reminder=oil', now: _now);
    await tapVisible(tester, button('Once'));
    await tapVisible(tester, button('Save changes'));
    expect(server.reminders.single['repeat'], isNull);
    expect(server.reminders.single['due_date'], '2027-01-15');
  });

  testWidgets('an old reading is flagged, never the date, and its owner says when', (tester) async {
    final server = garage(
      reminders: [
        reminder('tires', 'Rotate tires', km: '25000.0', far: '10000.0'),
        reminder('tax', 'Pay tax', date: '2027-01-20', every: 1, period: 'year'),
      ],
    );
    final storage = FakeStorage();
    FakeBrowser(tester);
    Future<void> at(DateTime day, [Map<String, String> saved = const {}]) async {
      await tester.pumpWidget(const SizedBox());
      await launch(tester, server, at: '/care', storage: storage, now: day, saved: saved);
    }

    // The last reading is from December 20.
    await at(DateTime(2027, 1, 19, 0, 1));
    expect(find.textContaining('days old'), findsNothing, reason: '30 days are still fine');
    await at(DateTime(2027, 1, 20, 0, 1));
    expect(find.text('Reading 31 days old'), findsOneWidget);
    expect(find.text('On track · 5,400\u00a0km left'), findsOneWidget, reason: 'the last known distance stays');
    expect(find.text('Due · Today'), findsOneWidget);

    await tapVisible(tester, find.text('Rotate tires'));
    expect(find.textContaining('The last reading is 31 days old'), findsOneWidget);
    await tapVisible(tester, inSheet('Update odometer'));
    await tester.enterText(find.byType(TextField).first, '24600');
    await tapVisible(tester, button('Save reading'));
    expect(find.byType(ReminderSheet), findsOneWidget, reason: 'back where it began');
    expect(find.text('Due soon · 400\u00a0km left'), findsWidgets);
    expect(find.textContaining('days old'), findsNothing);
    await tester.pump(const Duration(seconds: 5));

    // One account's choice, on this device.
    await at(DateTime(2027, 2, 10));
    expect(find.text('Reading 21 days old'), findsNothing);
    final account = page.savedPreferences['account']!;
    await at(DateTime(2027, 2, 10), {'account': account, kept('stale_after'): '14'});
    expect(find.text('Reading 21 days old'), findsOneWidget);
    await tapVisible(tester, iconButton(SignalIcons.settings));
    await tapVisible(tester, button('60'));
    expect(page.savedPreferences[kept('stale_after')], '60');
  });

  testWidgets('a viewer sees a schedule and cannot change it', (tester) async {
    final server = garage(reminders: [reminder('oil', 'Oil change', date: '2027-01-15', every: 12)]);
    server.garage = {...server.garage, 'role': 'viewer'};
    await launch(tester, server, at: '/care/reminder?reminder=oil', now: _now);
    expect(find.text('Every 12 months'), findsOneWidget);
    expect(find.descendant(of: find.byType(ReminderSheet), matching: find.byType(ActionRow)), findsNothing);
  });

  test('a copy from before schedules is fetched again, not misread', () async {
    final storage = FakeStorage(), store = LocalStore(storage.open, 'sari');
    addTearDown(store.close);
    await store.keepReminders('g', []);
    storage.databases.values.single.execute(
      '''UPDATE local_meta SET value = '{"garage_id":"g","reminders":[{"id":"1"}]}' WHERE name = 'reminders\'''',
    );
    expect(await store.reminders('g'), isNull);
  });
}
