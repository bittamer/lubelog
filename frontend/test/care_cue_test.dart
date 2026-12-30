import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/page_body.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show Reminder, Vehicle;
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/care/domain/cue.dart';
import 'package:odometrix/features/care/domain/due.dart';
import 'package:odometrix/features/care/domain/reminders.dart';
import 'package:odometrix/features/care/presentation/care_cue.dart';
import 'package:odometrix/features/dashboard/presentation/dashboard.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';
import 'package:odometrix/features/vehicles/domain/vehicle_choice.dart';
import 'package:odometrix/features/vehicles/presentation/vehicle_sheet.dart';

import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);

/// The vehicle's last reading is 18,742 km.
CareItem item(Map<String, Object?> data, {bool snoozed = false}) {
  final reminder = Reminder.fromJson(data);
  return CareItem(
    reminder,
    Vehicle.fromJson(xsr),
    Due.of(
      reminder,
      today: _now,
      distance: VehicleDistance.measure([
        Observation(id: 'r', at: DateTime(2026, 12, 14), value: Decimal.parse('18742'), unit: DistanceUnit.km),
      ]),
    ),
    snoozed: snoozed,
  );
}

String? lead(List<CareItem> items) => CareCue.of(items)?.item.reminder.id;
CareGauge? gauge(Map<String, Object?> data) => CareGauge.of(item(data));

FakeServer garage({List<Map<String, Object?>>? reminders}) =>
    FakeServer(
        signedIn: true,
        vehicles: [avanza, xsr, vario],
        records: [
          readingRecord('first', at: local(12, 1, 0, 0), value: '18124.0'),
          readingRecord('last', at: local(12, 14, 8, 20), value: '18742.0'),
        ],
      )
      ..reminders =
          reminders ??
          [
            reminder('oil', 'Oil change', date: '2027-03-01', km: '18800.0', every: 12, far: '5000.0'),
            reminder('over', 'Renew registration', vehicle: 'a', date: '2026-12-22'),
            reminder('gone', 'Old work', vehicle: 'v', date: '2026-12-01'),
          ];

class _WithoutReminders extends FakeServer {
  _WithoutReminders() : super(signedIn: true, vehicles: [avanza, xsr]);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) =>
      options.uri.path.endsWith('/reminders/')
      ? throw DioException.connectionError(requestOptions: options, reason: 'offline')
      : super.fetch(options, body, cancel);
}

Future<void> choose(WidgetTester tester, String name) async {
  await tapVisible(tester, find.widgetWithText(TextButton, 'All vehicles').first);
  await tapVisible(
    tester,
    find.descendant(of: find.byType(VehicleSheet), matching: find.widgetWithText(ActionRow, name)),
  );
}

void main() {
  group('what comes first:', () {
    final over = item(reminder('over', 'a', date: '2026-12-28'));
    final due = item(reminder('due', 'b', km: '18742.0'));
    final soon = item(reminder('soon', 'c', date: '2026-12-30'));
    final later = item(reminder('later', 'd', date: '2027-11-01'));

    test('overdue before due, due soon and later work', () {
      expect(lead([later, soon, due, over]), 'over');
      expect(lead([later, soon, due]), 'due');
      expect(lead([later, soon]), 'soon');
      expect(lead([later]), 'later');
      expect(CareCue.of([later, soon, due, over])!.more, 2);
      expect((CareCue.of([later])!.urgent, CareCue.of([later])!.attention), (false, 0));
    });

    test('a near distance before a far date, and the other way round', () {
      final near = item(reminder('near', 'e', km: '19342.0'));
      final far = item(reminder('far', 'f', km: '40000.0'));
      expect(near.due.status, DueStatus.onTrack);
      expect(lead([later, near]), 'near');
      expect(lead([far, later]), 'later');
      final care = [later, far, near]..sort(CareItem.mostUrgentFirst);
      expect(care, [near, later, far]);
    });

    test('paused, snoozed, planned and unmeasured work stays quiet', () {
      final quiet = [
        item(reminder('snoozed', 'g', date: '2026-12-01', snoozed: '2027-01-05'), snoozed: true),
        item(reminder('paused', 'h', date: '2026-12-01', every: 1, paused: '2026-12-02T00:00:00Z')),
        item(reminder('planned', 'i')),
        item(reminder('waits', 'j', far: '5000.0')),
      ];
      expect(lead(quiet), isNull);
      expect(CareCue.of([...quiet, soon])!.more, 0);
    });
  });

  group('the gauge', () {
    test('spans one interval, and never leaves it', () {
      final near = gauge(reminder('a', 'a', km: '18800.0', far: '5000.0'))!;
      expect([near.left, near.soon, near.byDate], [closeTo(.0116, 1e-6), closeTo(.1, 1e-6), false]);
      expect(gauge(reminder('a', 'a', km: '18000.0', far: '5000.0'))!.left, 0);
      expect(gauge(reminder('a', 'a', km: '18742.0', far: '5000.0'))!.left, 0);
      expect(gauge(reminder('a', 'a', km: '30000.0', far: '5000.0'))!.left, 1);
      expect(gauge(reminder('a', 'a', date: '2027-01-08', every: 100, period: 'day'))!.left, closeTo(.1, 1e-6));
    });

    test('follows the threshold with the least left, and its own warning', () {
      final both = gauge(reminder('a', 'a', date: '2027-12-01', km: '20000.0', every: 12, far: '5000.0'))!;
      expect(both.byDate, isFalse);
      final early = gauge(
        reminder('a', 'a', date: '2027-01-08', km: '23700.0', every: 12, far: '5000.0', warnDays: 36),
      )!;
      expect([early.byDate, early.soon], [true, closeTo(.1, 1e-6)]);
      expect(gauge(reminder('a', 'a', km: '20000.0', far: '5000.0', warnKm: '9000.0'))!.soon, 1);
    });

    test('needs an interval and something to measure', () {
      expect(gauge(reminder('a', 'a', date: '2026-12-22')), isNull);
      expect(gauge(reminder('a', 'a', km: '18800.0')), isNull);
      expect(gauge(reminder('a', 'a', far: '5000.0')), isNull);
    });
  });

  testWidgets('the overview leads to Care for all vehicles, without archived ones', (tester) async {
    final browser = FakeBrowser(tester);
    final container = await launch(tester, garage(), now: _now);
    final card = find.byType(CareCueCard);
    expect(find.descendant(of: card, matching: find.text('Renew registration')), findsOneWidget);
    expect(find.text('Overdue · 7 days ago'), findsOneWidget);
    expect(find.text('Dec 22, 2026 · Avanza'), findsOneWidget);
    expect(find.text('1 more needs attention'), findsOneWidget);
    expect(find.text('Old work'), findsNothing);
    expect(tester.getTopLeft(card).dy, lessThan(tester.getTopLeft(find.byType(CalendarFace)).dy));
    await tapVisible(tester, card);
    expect(browser.address, '/care');
    expect(container.read(vehicleChoiceProvider), isNull);
    expect(find.text('Oil change'), findsOneWidget);
    await browser.back();
    expect(browser.address, '/');
  });

  testWidgets('an archived vehicle alone raises nothing', (tester) async {
    await launch(
      tester,
      garage(
        reminders: [reminder('gone', 'Old work', vehicle: 'v', date: '2026-12-01')],
      ),
      now: _now,
    );
    expect(find.byType(CareCueCard), findsNothing);
    await tapVisible(tester, find.widgetWithText(TextButton, 'All vehicles').first);
    expect(find.byType(CareCueLine), findsNothing);
    expect(find.textContaining('attention'), findsNothing);
  });

  testWidgets('a schedule takes over the dial and keeps the distance in reach', (tester) async {
    final handle = tester.ensureSemantics(), browser = FakeBrowser(tester);
    await launch(tester, garage(), now: _now);
    await choose(tester, 'XSR 155');
    expect(find.byType(CareDial), findsOneWidget);
    expect(find.byType(DashboardDial), findsNothing);
    expect(find.text('58\u00a0km left'), findsOneWidget);
    expect(find.text('Every 5,000\u00a0km'), findsOneWidget);
    // In words as well, and as one button.
    expect(
      tester.getSemantics(find.byType(CareCueStrip)),
      isSemantics(
        label: 'Oil change\nDue soon · 58\u00a0km left · Every 5,000\u00a0km\n18,800\u00a0km or Mar 1, 2027',
        hint: 'Opens Care',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(find.widgetWithText(DashboardMetric, 'Distance'), findsOneWidget);
    await tapVisible(tester, find.byType(CareCueStrip));
    expect(browser.address, '/care');
    expect(find.text('Oil change'), findsOneWidget);
    expect(find.text('Renew registration'), findsNothing);
    await browser.back();
    await tapVisible(tester, find.widgetWithText(DashboardMetric, 'Distance'));
    expect(browser.address, '/stats');
    handle.dispose();
  });

  testWidgets('without a schedule the dial shows the distance and no maximum', (tester) async {
    await launch(tester, garage(reminders: []), now: _now);
    await choose(tester, 'XSR 155');
    expect(find.byType(DashboardDial), findsOneWidget);
    expect(tester.widget<DashboardDial>(find.byType(DashboardDial)).calendar, isNull);
    expect(find.byType(CareCueStrip), findsNothing);
    expect(find.widgetWithText(DashboardMetric, 'Distance'), findsNothing);
  });

  testWidgets('one-off work gets a cue but no gauge', (tester) async {
    await launch(
      tester,
      garage(reminders: [reminder('once', 'Emissions test', date: '2027-01-03')]),
      now: _now,
    );
    await choose(tester, 'XSR 155');
    expect(find.text('Due soon · 5 days left'), findsOneWidget);
    expect(find.byType(CareDial), findsNothing);
    expect(find.byType(DashboardDial), findsOneWidget);
  });

  testWidgets('an old reading is labelled, and the last known distance stays', (tester) async {
    final server = garage(), later = _now.add(const Duration(days: 30));
    await launch(tester, server, now: later);
    await choose(tester, 'XSR 155');
    expect(find.text('58\u00a0km left'), findsOneWidget);
    expect(find.text('Reading 45 days old'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(TextButton, 'XSR 155').first);
    expect(find.descendant(of: find.byType(CareCueLine), matching: find.text('Reading 45 days old')), findsOneWidget);
  });

  testWidgets('the selector leads to the work of one vehicle', (tester) async {
    final browser = FakeBrowser(tester);
    final container = await launch(tester, garage(), now: _now);
    await tapVisible(tester, find.widgetWithText(TextButton, 'All vehicles').first);
    expect(find.text('2 active · 2 need attention'), findsOneWidget);
    expect(find.byType(CareCueLine), findsNWidgets(2));
    await tapVisible(tester, find.widgetWithText(CareCueLine, 'Oil change'));
    expect(browser.address, '/care');
    expect(container.read(vehicleChoiceProvider), 'x');
    expect(find.byType(VehicleSheet), findsNothing);
    expect(find.text('Renew registration'), findsNothing);
    await browser.back();
    expect(browser.address, '/', reason: 'the sheet left no entry behind');
  });

  testWidgets('snoozing in Care quiets Home, and its end brings the cue back', (tester) async {
    var now = _now;
    final server = garage(
      reminders: [reminder('over', 'Renew registration', vehicle: 'a', date: '2026-12-22', snoozed: '2027-01-05')],
    );
    final storage = FakeStorage();
    final first = await launch(tester, server, storage: storage, clock: () => now);
    expect(find.byType(CareCueCard), findsNothing);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    now = DateTime(2027, 1, 5, 8);
    await launch(tester, server, storage: storage, clock: () => now);
    expect(find.text('Overdue · 14 days ago'), findsOneWidget);
  });

  testWidgets('Home never passes for having nothing due when nobody knows', (tester) async {
    await launch(tester, _WithoutReminders(), now: _now);
    expect(find.byType(CareCueCard), findsNothing);
    expect(find.textContaining('Your reminders aren’t on this device yet'), findsOneWidget);
    await choose(tester, 'XSR 155');
    expect(find.textContaining('Your reminders aren’t on this device yet'), findsOneWidget);
  });

  // Compare these with docs/design/care-cues.html.
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    for (final (name, at, size, language) in const [
      ('cue-overview', '/', Size(412, 844), 'en'),
      ('cue-overview-id-280', '/', Size(280, 800), 'id'),
      ('cue-vehicle', '/', Size(412, 844), 'en'),
      ('cue-vehicle-id-280', '/', Size(280, 1000), 'id'),
      ('cue-overdue-id-280', '/', Size(280, 800), 'id'),
      ('cue-selector', '/choose-vehicle', Size(412, 844), 'en'),
      ('cue-selector-id-280', '/choose-vehicle', Size(280, 844), 'id'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final id = language == 'id', late = name.contains('overdue');
        final server =
            FakeServer(
                signedIn: true,
                vehicles: [if (!name.contains('vehicle') && !late) avanza, xsr],
                records: [
                  readingRecord('1', at: local(10, 1, 0, 0), value: '18124.0'),
                  readingRecord('2', at: local(late ? 12 : 11, 14, 8, 20), value: '18742.0'),
                ],
              )
              ..reminders = [
                reminder(
                  '1',
                  id ? 'Ganti oli mesin' : 'Oil change',
                  date: '2027-03-15',
                  km: late ? '18600.0' : '18800.0',
                  every: 12,
                  far: '5000.0',
                ),
                if (!late)
                  reminder('2', id ? 'Perpanjang STNK' : 'Renew registration', vehicle: 'a', date: '2026-12-22'),
                if (!late) reminder('3', id ? 'Bayar asuransi' : 'Pay insurance', date: '2027-01-02'),
              ];
        await launch(tester, server, at: at, size: size, saved: {'language': language, 'theme': theme.name}, now: _now);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }
  }

  // Long names, large text and the narrowest windows. An overflow throws.
  for (final width in [240.0, 280.0, 320.0, 412.0]) {
    testWidgets('cues fit ${width.toInt()} px at any text size', (tester) async {
      for (final language in ['en', 'id']) {
        for (final scale in [1.0, 2.0]) {
          for (final one in [true, false]) {
            for (final at in ['/', '/choose-vehicle']) {
              final server = garage(
                reminders: [
                  reminder(
                    'long',
                    'Servis berkala besar dan ganti oli mesin di bengkel resmi',
                    date: '2027-12-31',
                    km: '18800.0',
                    every: 999,
                    period: 'day',
                    far: '9999999.9',
                    warnKm: '9999999.9',
                  ),
                  reminder('two', 'Perpanjang STNK dan bayar pajak tahunan', date: '2027-01-01'),
                ],
              );
              if (one) server.vehicles = [xsr];
              await launch(
                tester,
                server,
                at: at,
                size: Size(width, 640),
                textScale: scale,
                saved: {'language': language, 'theme': 'dark'},
                now: _now.add(const Duration(days: 40)),
              );
              expect(find.byType(at == '/' ? (one ? CareCueStrip : CareCueCard) : CareCueLine), findsOneWidget);
              for (final button in find.byType(TextButton).evaluate()) {
                expect(button.size!.height, greaterThanOrEqualTo(46), reason: '$at in $language');
                expect(button.size!.width, lessThanOrEqualTo(width));
              }
              await tester.pumpWidget(const SizedBox());
            }
          }
        }
      }
    });
  }
}
