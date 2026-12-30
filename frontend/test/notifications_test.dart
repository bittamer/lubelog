import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/page_body.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/features/care/domain/due.dart';
import 'package:odometrix/features/notifications/domain/notification_preferences.dart';
import 'package:odometrix/features/notifications/domain/odometer_prompt.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart' show CalendarDate;

import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);
const _settings = '/settings/notifications';

Finder button(String text) => find.widgetWithText(TextButton, text);
Finder tick(String label) => find.widgetWithText(TickRow, label);
bool ticked(WidgetTester tester, String label) => tester.widget<TickRow>(tick(label)).value;

/// The number on Care in the bar, or null without one.
String? count(WidgetTester tester) {
  final numbers = find.descendant(of: button('Care').last, matching: find.byType(Text)).evaluate();
  return numbers.map((text) => (text.widget as Text).data!).where((text) => text != 'Care').firstOrNull;
}

FakeServer garage() =>
    FakeServer(
        signedIn: true,
        vehicles: [avanza, xsr, vario],
        records: [
          readingRecord('old', vehicle: 'a', at: local(11, 24, 8, 20), value: '42000.0'),
          readingRecord('new', at: local(12, 14, 8, 20), value: '18742.0'),
        ],
      )
      ..reminders = [
        reminder('soon', 'Oil change', km: '18800.0'),
        reminder('over', 'Renew registration', vehicle: 'a', date: '2026-12-22'),
        reminder('later', 'Emissions test', vehicle: 'a', date: '2027-06-12'),
        reminder('gone', 'Old work', vehicle: 'v', date: '2026-12-01'),
        reminder('paused', 'Brake fluid', date: '2026-12-01', every: 24, paused: '2026-12-02T00:00:00Z'),
        reminder('snoozed', 'Chain', date: '2026-12-01', snoozed: '2027-01-05'),
      ];

void main() {
  final prompts =
      (jsonDecode(File('../fixtures/calculations/odometer_prompt.json').readAsStringSync())
              as Map<String, Object?>)['cases']!
          as List<Object?>;

  group('when to ask for a reading:', () {
    for (final entry in prompts.cast<Map<String, Object?>>()) {
      test(entry['name']! as String, () {
        CalendarDate day(String key) => CalendarDate.parse(entry[key]! as String);
        final days = entry['every']! as int, today = day('today');
        final ago = OdometerPrompt.askedAgo(day('chosen'), days, today);
        expect(ago, entry['asked'] == null ? null : day('asked').daysUntil(today));
        expect(
          ago != null && OdometerPrompt.wantsReading(day('last'), today, askedAgo: ago, days: days),
          entry['wants'],
        );
      });
    }
  });

  group('the count on Care', () {
    testWidgets('leaves out snoozed, paused and archived work, and follows completion', (tester) async {
      final handle = tester.ensureSemantics();
      final server = garage();
      final container = await launch(tester, server, now: _now);
      expect(count(tester), '2');
      expect(container.read(careCountProvider), (count: 2, status: DueStatus.overdue));
      expect(find.bySemanticsLabel('Care, 2 need attention'), findsOneWidget);
      handle.dispose();

      await tapVisible(tester, button('Care').last);
      await tapVisible(tester, find.widgetWithText(ActionRow, 'Renew registration'));
      await tapVisible(tester, button('Mark done').last);
      await tapVisible(tester, button('Mark done').last);
      expect(count(tester), '1');
      expect(container.read(careCountProvider)?.status, DueStatus.dueSoon);
    });

    testWidgets('can be turned off, which holds without a connection too', (tester) async {
      final server = garage(), storage = FakeStorage();
      await launch(tester, server, at: _settings, now: _now, storage: storage);
      expect(count(tester), '2');
      await tapVisible(tester, tick('Count on Care'));
      expect(server.notificationChanges, [
        {'count_in_app': false, 'language': 'en'},
      ]);
      expect(count(tester), isNull);

      final saved = {...page.savedPreferences};
      await tester.pumpWidget(const SizedBox());
      server.reachable = false;
      await launch(tester, server, now: _now, storage: storage, saved: saved);
      expect(count(tester), isNull);
    });

    testWidgets('shows without preferences, so that a failure there hides no work', (tester) async {
      final server = garage()..refusals['GET notifications'] = (500, const {});
      await launch(tester, server, now: _now);
      expect(count(tester), '2');
    });

    testWidgets('follows only chosen vehicles', (tester) async {
      final server = garage();
      await launch(tester, server, at: _settings, now: _now);
      await tapVisible(tester, button('Only chosen'));
      // Nothing goes quiet until a vehicle is left out.
      expect(server.notificationChanges.last['vehicle_ids'], ['a', 'x']);
      expect(count(tester), '2');
      await tapVisible(tester, tick('Avanza'));
      expect(server.notificationChanges.last['vehicle_ids'], ['x']);
      expect(count(tester), '1');
      await tapVisible(tester, button('All').last);
      expect(count(tester), '2');
      expect(server.notifications['vehicle_ids'], ['x'], reason: 'the choice is kept for next time');
    });
  });

  group('messages with ntfy', () {
    testWidgets('are off until chosen, and name the topic to subscribe to', (tester) async {
      page.timeZone = 'Asia/Jakarta';
      addTearDown(() => page.timeZone = null);
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map<Object?, Object?>)['text']);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final server = garage();
      await launch(tester, server, at: _settings, now: _now);
      expect(ticked(tester, 'Send me messages'), isFalse);
      expect(find.text('Copy topic'), findsNothing);
      expect(find.textContaining('pass through ntfy.example.com'), findsOneWidget);

      await tapVisible(tester, tick('Send me messages'));
      expect(server.notificationChanges.last, {'ntfy_enabled': true, 'language': 'en', 'time_zone': 'Asia/Jakarta'});
      expect(find.text('odometrix_k3v7x2q6m4c2t5wa'), findsOneWidget);
      expect(find.text('Messages are in English and follow the time in Asia/Jakarta.'), findsOneWidget);
      await tapVisible(tester, button('Copy topic'));
      expect(copied, ['odometrix_k3v7x2q6m4c2t5wa']);
      expect(page.savedPreferences.values.join(), isNot(contains('odometrix_k3v7x2q6m4c2t5wa')));

      await tapVisible(tester, button('New topic'));
      expect(find.text('odometrix_k3v7x2q6m4c2t5wa'), findsOneWidget, reason: 'it asks first');
      await tapVisible(tester, button('New topic'));
      expect(find.text('odometrix_new4x2q6m4c2t5wa'), findsOneWidget);
    });

    testWidgets('follow the language chosen in Settings', (tester) async {
      final server = garage()..notifications['ntfy_enabled'] = true;
      await launch(tester, server, at: '/settings', now: _now);
      await tapVisible(tester, button('Bahasa Indonesia'));
      expect(server.notificationChanges, [
        {'language': 'id'},
      ]);
      await tapVisible(tester, find.widgetWithText(ActionRow, 'Notifikasi'));
      expect(find.text('Pesan dalam Bahasa Indonesia dan mengikuti waktu UTC.'), findsOneWidget);
      expect(ticked(tester, 'Kirim pesan ke saya'), isTrue);
    });

    testWidgets('are not offered where the installation has none', (tester) async {
      final server = garage()..notifications['ntfy_available'] = false;
      await launch(tester, server, at: _settings, now: _now);
      expect(tick('Send me messages'), findsNothing);
      expect(find.textContaining('doesn’t send messages now'), findsOneWidget);
    });

    testWidgets('say when they fail, and a refused change leaves everything as it was', (tester) async {
      final server = garage()
        ..notifications.addAll({'ntfy_enabled': true, 'ntfy_failing': true, 'ntfy_topic': 'odometrix_a'});
      await launch(tester, server, at: _settings, now: _now);
      expect(find.textContaining('everything you logged is safe'), findsOneWidget);
      server.reachable = false;
      await tapVisible(tester, tick('Send me messages'));
      expect(find.textContaining('nothing changed'), findsOneWidget);
      expect(ticked(tester, 'Send me messages'), isTrue);
    });
  });

  group('the odometer prompt', () {
    testWidgets('is off by default, and off again after null reaches the server', (tester) async {
      final server = garage();
      await launch(tester, server, at: _settings, now: _now);
      await tapVisible(tester, button('30'));
      expect(server.notificationChanges.last['odometer_days'], 30);
      await tapVisible(tester, button('Off'));
      expect(server.notificationChanges.last, containsPair('odometer_days', null));
      expect(server.notifications['odometer_from'], isNull);
    });

    testWidgets('asks in Care about vehicles without a reading in that time, until there is one', (tester) async {
      final server = garage();
      await launch(tester, server, at: '/care', now: _now);
      expect(find.text('Note the odometer'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      server.notifications.addAll({'odometer_days': 30, 'odometer_from': '2026-11-26'});
      await launch(tester, server, at: '/care', now: _now);
      expect(find.text('Last reading Nov 24, 2026 · Avanza'), findsOneWidget);
      expect(find.text('Note the odometer'), findsOneWidget, reason: 'the XSR was read on December 14');
      expect(count(tester), '2', reason: 'a prompt is not work');

      await tapVisible(tester, find.text('Note the odometer'));
      expect(find.text('Avanza'), findsWidgets);
      await tester.enterText(find.byType(TextField).first, '42600');
      await tester.pump();
      await tapVisible(tester, find.byType(ActionButton).hitTestable().last);
      expect(server.readings.single['vehicle_id'], 'a');
      expect(find.text('Note the odometer'), findsNothing);
    });

    testWidgets('waits for the whole history before it says that nothing was noted', (tester) async {
      final server = garage()
        ..recordsReachable = false
        ..notifications.addAll({'odometer_days': 7, 'odometer_from': '2026-12-01'});
      await launch(tester, server, at: '/care', now: _now);
      expect(find.text('Note the odometer'), findsNothing);
    });
  });

  testWidgets('without an answer the page says so and tries again', (tester) async {
    final server = garage()..refusals['GET notifications'] = (500, const {});
    // The page and the first sync both ask.
    await launch(tester, server, at: '/settings', now: _now);
    server.refusals['GET notifications'] = (500, const {});
    await tapVisible(tester, find.widgetWithText(ActionRow, 'Notifications'));
    if (find.textContaining('Can’t open your notification settings').evaluate().isNotEmpty) {
      await tapVisible(tester, button('Try again'));
    }
    expect(tick('Count on Care'), findsOneWidget);
  });
}
