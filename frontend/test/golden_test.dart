import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/sheet.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/attachments/presentation/add_files.dart';
import 'package:odometrix/features/attachments/presentation/file_row.dart';

import 'support.dart';

final _detailed = {
  ...avanza,
  'make': 'Toyota',
  'model': 'Avanza 1.5 G',
  'license_plate': 'D 1482 AFK',
  'fuel_tank_litres': '43.00',
  'purchased_at': '2022-03-14',
  'purchase_price': '251900000.000',
  'purchase_currency': 'IDR',
  'purchase_odometer_km': 12,
  'notes': 'Spare key with Ibu.',
};
final _pictured = {..._detailed, 'photo_version': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0009'};

final _now = DateTime(2026, 12, 29, 14, 5);

/// Compare sign-in and recovery with auth-signin.html in docs/design, sessions, confirming and deleting with
/// sessions-security.html, vehicles with vehicles.html, readings with capture-reading.html, offline
/// states with offline-garage.html, odometers that change with meter-changes.html, files with
/// attachments.html, reminders with care.html, notifications with notifications.html, unified timeline and filters with history.html and the rest with
/// app-shell.html. Update with "flutter test --update-goldens".
const _oilChange = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0301', _insurance = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0303';

void main() {
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('sign-in, ${theme.name}', (tester) async {
      await launch(tester, FakeServer(), theme: theme);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sign-in-${theme.name}.png'));

      await enterCredentials(tester, secret: 'wrong');
      await tester.tap(signInButton);
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sign-in-wrong-${theme.name}.png'));
    });

    for (final (name, mode, at, size) in const [
      ('sign-in-hybrid', 'hybrid', '/', Size(412, 844)),
      ('sign-in-oidc', 'oidc', '/', Size(412, 844)),
      ('sign-in-cancelled', 'oidc', '/sign-in?notice=access_denied', Size(412, 844)),
      ('sign-in-refused-280', 'hybrid', '/sign-in?notice=not_allowed', Size(280, 844)),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        await launch(
          tester,
          FakeServer(mode: mode),
          theme: theme,
          at: at,
          size: size,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    testWidgets('a shared device and a recovery link, ${theme.name}', (tester) async {
      await launch(tester, FakeServer(), theme: theme);
      await tapVisible(tester, find.byType(TickRow));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sign-in-shared-${theme.name}.png'));
      await tester.pumpWidget(const SizedBox());

      await launch(
        tester,
        FakeServer(mode: 'oidc'),
        theme: theme,
        at: '/auth/recovery?token=spent',
      );
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/recovery-${theme.name}.png'));
      await tapVisible(tester, find.byType(ActionButton).first);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/recovery-spent-${theme.name}.png'));
    });

    for (final (name, at, size, language) in const [
      ('notifications', '/settings/notifications', Size(412, 1240), 'en'),
      ('notifications-id-280', '/settings/notifications', Size(280, 1640), 'id'),
      ('notifications-wide', '/settings/notifications', Size(1180, 720), 'en'),
      ('odometer-prompt', '/care', Size(412, 844), 'en'),
      ('odometer-prompt-id-280', '/care', Size(280, 844), 'id'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server =
            FakeServer(
                signedIn: true,
                vehicles: [avanza, xsr],
                records: [
                  readingRecord('old', vehicle: 'a', at: local(11, 24, 8, 20), value: '42000.0'),
                  readingRecord('new', at: local(12, 14, 8, 20), value: '18742.0'),
                ],
              )
              ..reminders = [
                reminder('over', 'Renew registration', vehicle: 'a', date: '2026-12-22'),
                reminder('soon', 'Oil change', date: '2027-01-02'),
              ]
              ..notifications.addAll({
                'all_vehicles': at == '/care',
                'vehicle_ids': ['a'],
                'odometer_days': 30,
                'odometer_from': '2026-11-26',
                'ntfy_enabled': true,
                'ntfy_topic': 'odometrix_k3v7x2q6m4c2t5wa',
                'language': language,
                'time_zone': 'Asia/Jakarta',
              });
        final saved = {'language': language, 'theme': theme.name};
        await launch(tester, server, at: at, size: size, saved: saved, now: _now);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    testWidgets('sessions, confirming and deleting, ${theme.name}', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [avanza])..proven = false;
      Future<void> golden(String name) =>
          expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      await launch(tester, server, theme: theme, at: '/settings/sessions', size: const Size(412, 1000));
      await golden('sessions');
      await tapVisible(tester, find.widgetWithText(TextButton, 'Sign out other devices').first);
      await golden('confirm');
      await tester.pumpWidget(const SizedBox());

      await launch(tester, server, theme: theme, at: '/vehicles/a/delete');
      await golden('vehicle-delete');
      await tapVisible(tester, find.byType(ActionButton).hitTestable().first);
      await golden('vehicle-delete-confirm');
      await tester.pumpWidget(const SizedBox());

      final saved = {'language': 'id', 'theme': theme.name};
      await launch(tester, server, at: '/settings/sessions', size: const Size(280, 1200), saved: saved);
      await golden('sessions-id-280');
      await tester.pumpWidget(const SizedBox());

      final provided = FakeServer(signedIn: true, mode: 'oidc', method: 'oidc');
      const back = '/settings/sessions?identity=different_account';
      await launch(tester, provided, theme: theme, at: back, size: const Size(1180, 720));
      await golden('sessions-provider-wide');
    });

    testWidgets('settings in a provider session, ${theme.name}', (tester) async {
      final server = FakeServer(signedIn: true, mode: 'hybrid', method: 'oidc');
      await launch(tester, server, theme: theme, at: '/settings', size: const Size(412, 1240));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/settings-provider-${theme.name}.png'));
    });

    for (final (name, at, size) in const [
      ('home', '/', Size(412, 844)),
      ('history', '/history', Size(412, 844)),
      ('settings', '/settings', Size(412, 1100)),
      ('about', '/settings/about', Size(412, 1400)),
      ('add', '/stats/add', Size(412, 844)),
      ('selector', '/care/choose-vehicle', Size(412, 844)),
      ('home-wide', '/', Size(1180, 720)),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        await launch(tester, FakeServer(signedIn: true), theme: theme, at: at, size: size);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    for (final (name, at, size, vehicles) in [
      ('vehicle', '/', const Size(412, 844), [xsr]),
      ('all-vehicles', '/', const Size(412, 844), [avanza, xsr, ioniq, vario]),
      ('all-vehicles-wide', '/', const Size(1180, 720), [avanza, xsr, ioniq, vario]),
      ('vehicle-selector', '/care/choose-vehicle', const Size(412, 844), [avanza, xsr, ioniq, vario]),
      ('add-electric', '/add', const Size(412, 844), [ioniq]),
      ('add-any', '/add', const Size(412, 844), [outlander, xsr]),
      ('vehicles', '/vehicles', const Size(412, 844), [avanza, xsr, ioniq, vario]),
      ('vehicle-profile', '/vehicles/a', const Size(412, 1500), [_detailed, vario]),
      ('vehicle-archived', '/vehicles/v', const Size(412, 1000), [_detailed, vario]),
      ('vehicle-edit', '/vehicles/a/edit', const Size(412, 1900), [_detailed]),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server = FakeServer(signedIn: true, vehicles: vehicles);
        await launch(tester, server, theme: theme, at: at, size: size, now: _now);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    testWidgets('an incomplete new vehicle, ${theme.name}', (tester) async {
      await launch(tester, FakeServer(signedIn: true), theme: theme, at: '/vehicles/new', size: const Size(412, 900));
      await tapVisible(tester, find.byType(ActionButton).last);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/vehicle-new-${theme.name}.png'));
    });

    for (final (name, at) in [
      ('vehicle', '/'),
      ('vehicle-new', '/vehicles/new'),
      ('vehicle-selector', '/choose-vehicle'),
    ]) {
      testWidgets('$name on the narrowest phone in Indonesian, ${theme.name}', (tester) async {
        await launch(
          tester,
          FakeServer(signedIn: true, vehicles: [_detailed, if (name == 'vehicle-selector') xsr]),
          now: _now,
          at: at,
          size: const Size(280, 900),
          saved: {'language': 'id', 'theme': theme.name},
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-id-280-${theme.name}.png'));
      });
    }

    testWidgets('new vehicle on the narrowest phone, ${theme.name}', (tester) async {
      await launch(tester, FakeServer(signedIn: true), theme: theme, at: '/vehicles/new', size: const Size(280, 900));
      await tapVisible(tester, find.widgetWithText(TextButton, 'Combustion'));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/vehicle-new-280-${theme.name}.png'));
    });

    testWidgets('a photo and the calendar, ${theme.name}', (tester) async {
      final server = FakeServer(signedIn: true, vehicles: [_pictured, xsr])..photos['a'] = smallPhoto;
      await launch(tester, server, theme: theme, at: '/choose-vehicle', now: _now);
      await showPhotos(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/vehicle-photo-${theme.name}.png'));
      await settle(tester);
      await tester.pumpWidget(const SizedBox());

      await launch(tester, server, theme: theme, at: '/vehicles/a/edit', size: const Size(412, 1900));
      await tapVisible(tester, find.byType(DateField).first);
      tester.view.physicalSize = const Size(412, 844);
      await showPhotos(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/calendar-${theme.name}.png'));
      await settle(tester);
    });

    // Compare these with docs/design/capture-reading.html.
    for (final (name, at, size, language) in const [
      ('reading', '/odometer', Size(412, 844), 'en'),
      ('reading-id-280', '/odometer', Size(280, 844), 'id'),
      ('reading-wide', '/odometer', Size(1180, 720), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        await launch(
          tester,
          FakeServer(signedIn: true, vehicles: [avanza, xsr]),
          at: at,
          size: size,
          saved: {'language': language, 'theme': theme.name, kept('vehicle'): 'x'},
          now: _now,
        );
        await tester.enterText(find.byType(TextField).first, language == 'en' ? '18,742' : '18.742');
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    testWidgets('a reading this device could not store, ${theme.name}', (tester) async {
      final storage = FakeStorage();
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [xsr]),
        theme: theme,
        at: '/odometer',
        storage: storage,
        now: _now,
      );
      storage.full = true;
      await tester.enterText(find.byType(TextField).first, '18,742');
      await tapVisible(tester, find.byType(ActionButton).last);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/reading-failed-${theme.name}.png'));
    });

    for (final (name, at, size, language, vehicles) in [
      ('home-reading', '/', const Size(412, 844), 'en', [xsr]),
      ('home-reading-id-280', '/', const Size(280, 844), 'id', [xsr]),
      ('home-reading-wide', '/', const Size(1180, 720), 'en', [xsr]),
      ('timeline', '/history', const Size(412, 844), 'en', [avanza, xsr]),
      ('timeline-id-280', '/history', const Size(280, 844), 'id', [avanza, xsr]),
      ('timeline-wide', '/history', const Size(1180, 720), 'en', [avanza, xsr]),
      ('sync', '/history/sync', const Size(412, 844), 'en', [avanza, xsr]),
    ]) {
      testWidgets('$name with a waiting record, ${theme.name}', (tester) async {
        final server = FakeServer(
          signedIn: true,
          vehicles: vehicles,
          records: [
            readingRecord('2', vehicle: vehicles.first['id']! as String, at: local(12, 14, 8, 20), value: '18612.0'),
            readingRecord('3', at: local(11, 30, 17, 41), value: '18204.0'),
          ],
        );
        final storage = FakeStorage();
        await launch(tester, server, storage: storage, now: _now);
        await tester.pumpWidget(const SizedBox());
        await saveOffline(storage, '18742', notes: 'Before the Bandung trip');
        server.recordsReachable = false;
        await launch(
          tester,
          server,
          storage: storage,
          at: at,
          size: size,
          saved: {'language': language, 'theme': theme.name},
          now: _now,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/offline-garage.html.
    for (final (name, at, size, language, garage, days) in const [
      ('offline-home', '/', Size(412, 844), 'en', true, 0),
      ('offline-missing', '/', Size(412, 844), 'en', false, 0),
      ('offline-locked', '/', Size(412, 844), 'en', true, 31),
      ('offline-history', '/history', Size(412, 844), 'en', true, 0),
      ('offline-history-id-280', '/history', Size(280, 844), 'id', true, 0),
      ('offline-history-wide', '/history', Size(1180, 720), 'en', true, 0),
      ('offline-archived', '/vehicles/v/history', Size(412, 844), 'en', true, 0),
      ('offline-sync-id-280', '/sync', Size(280, 844), 'id', true, 0),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server =
            FakeServer(
                signedIn: true,
                vehicles: [_pictured, xsr, vario],
                records: [
                  readingRecord('1', at: local(12, 29, 14, 5), value: '18742.0'),
                  readingRecord('2', vehicle: 'a', at: local(12, 14, 8, 20), value: '48612.0'),
                  readingRecord('3', at: local(11, 30, 17, 41), value: '18204.0'),
                  readingRecord('4', vehicle: 'v', at: local(12, 2, 7, 12), value: '40000.0'),
                  readingRecord('5', vehicle: 'v', at: local(11, 9, 18, 30), value: '39612.0'),
                  readingRecord('6', vehicle: 'v', at: local(11, 1, 9, 5), value: '39480.0'),
                ],
              )
              ..photos['a'] = smallPhoto
              ..garageReachable = garage;
        final storage = FakeStorage();
        // Preserve a missing archive for History by avoiding Overview's automatic refresh.
        final missingArchive = name.startsWith('offline-history') || name == 'offline-archived';
        await launch(tester, server, storage: storage, now: _now, at: missingArchive ? '/history' : '/');
        final account = page.savedPreferences['account']!;
        await tester.pumpWidget(const SizedBox());
        server.reachable = false;
        await launch(
          tester,
          server,
          storage: storage,
          at: at,
          size: size,
          saved: {'language': language, 'theme': theme.name, 'account': account},
          now: _now.add(Duration(days: days)),
          storageKept: true,
        );
        await showPhotos(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/care.html.
    for (final (name, at, size, language) in const [
      ('care', '/care', Size(412, 844), 'en'),
      ('care-id-280', '/care', Size(280, 1000), 'id'),
      ('care-wide', '/care', Size(1180, 720), 'en'),
      ('care-reminder', '/care/reminder?reminder=3', Size(412, 844), 'en'),
      ('care-edit-id-280', '/care/edit?reminder=3', Size(280, 844), 'id'),
      ('care-new', '/care/new-reminder', Size(412, 844), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server = FakeServer(
          signedIn: true,
          vehicles: [avanza, xsr],
          records: [
            readingRecord('1', at: local(12, 14, 8, 20), value: '18742.0'),
            readingRecord('2', vehicle: 'a', at: local(12, 14, 8, 20), value: '48612.0'),
          ],
        );
        server.reminders = [
          reminder('1', 'Renew registration', vehicle: 'a', date: '2026-12-22'),
          reminder('2', 'Pay insurance', date: '2026-12-29'),
          reminder(
            '3',
            'Oil change',
            date: '2027-01-15',
            km: '18800.0',
            snoozed: '2027-01-05',
            notes: 'The workshop keeps the filter.',
          ),
          reminder('4', 'Rotate tires', vehicle: 'a', km: '50000.0'),
          reminder('5', 'Emissions test', vehicle: 'a', date: '2027-02-12'),
          reminder('6', 'Look into the front brake squeal'),
        ];
        await launch(tester, server, at: at, size: size, saved: {'language': language, 'theme': theme.name}, now: _now);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // The part of docs/design/care.html about schedules.
    for (final (name, at, size, language) in const [
      ('schedules', '/care', Size(412, 844), 'en'),
      ('schedules-id-280', '/care', Size(280, 1000), 'id'),
      ('schedule', '/care/reminder?reminder=1', Size(412, 844), 'en'),
      ('schedule-stale-id-280', '/care/reminder?reminder=2', Size(280, 1000), 'id'),
      ('schedule-paused', '/care/reminder?reminder=4', Size(412, 844), 'en'),
      ('schedule-edit', '/care/edit?reminder=1', Size(412, 1500), 'en'),
      ('schedule-visit', '/history/new-reminder?visit=3', Size(412, 1300), 'en'),
      ('schedule-visit-id-280', '/history/new-reminder?visit=3&logged=1', Size(280, 1500), 'id'),
      ('schedule-visit-wide', '/history/new-reminder?visit=3', Size(1180, 1200), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server = FakeServer(
          signedIn: true,
          vehicles: [avanza, xsr],
          records: [
            readingRecord('1', at: local(12, 14, 8, 20), value: '18742.0'),
            readingRecord('2', vehicle: 'a', at: local(11, 14, 8, 20), value: '48612.0'),
            {
              ...readingRecord('3', at: local(12, 14, 8, 20), value: '19500.0'),
              'record_type': 'maintenance',
              'description': language == 'en' ? 'Oil change' : 'Ganti oli mesin',
              'maintenance': {'category': 'service', 'workshop': '', 'tags': <String>[], 'items': <Object>[]},
            },
          ].skip(name.startsWith('schedule-visit') ? 1 : 0).take(2).toList(),
        );
        server.reminders = [
          reminder('1', 'Oil change', date: '2027-01-15', km: '18800.0', every: 12, far: '5000.0', warnDays: 14),
          reminder('2', 'Rotate tires', vehicle: 'a', km: '50000.0', far: '10000.0'),
          reminder('3', 'Coolant', date: '2028-06-01', every: 2, period: 'year', far: '40000.0'),
          reminder(
            '4',
            'Pay insurance',
            vehicle: 'a',
            date: '2026-12-22',
            every: 1,
            period: 'year',
            fixed: true,
            paused: '2026-12-20T00:00:00Z',
          ),
        ];
        await launch(tester, server, at: at, size: size, saved: {'language': language, 'theme': theme.name}, now: _now);
        if (at.contains('visit=')) {
          await tester.enterText(find.byType(TextField).at(1), '6');
          await tester.enterText(find.byType(TextField).at(2), language == 'en' ? '5,000' : '5.000');
          await tapVisible(tester, find.byType(Disclosure));
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // The part of docs/design/care.html about completing them.
    for (final (name, at, size, language) in const [
      ('complete-payment', '/care/new-reminder', Size(412, 1160), 'en'),
      ('complete-payment-id-280', '/care/new-reminder', Size(280, 1300), 'id'),
      ('complete-sheet', '/care/reminder?reminder=$_insurance', Size(412, 844), 'en'),
      ('complete-visit', '/care/maintenance?vehicle=x', Size(412, 844), 'en'),
      ('complete-visit-wide', '/care/maintenance?vehicle=x', Size(1180, 844), 'en'),
      ('complete-earlier', '/care/maintenance?vehicle=x', Size(412, 844), 'en'),
      ('complete-expense', '/care/expense?vehicle=x', Size(412, 844), 'en'),
      ('complete-expense-id-280', '/care/expense?vehicle=x', Size(280, 844), 'id'),
      ('complete-waiting', '/care', Size(412, 844), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server = FakeServer(
          signedIn: true,
          vehicles: [xsr],
          records: [readingRecord('1', at: local(12, 14, 8, 20), value: '18742.0')],
        );
        final en = language == 'en';
        server.reminders = [
          reminder(_oilChange, 'Oil change', date: '2027-01-15', km: '20000.0', every: 12, far: '5000.0'),
          reminder(
            _insurance,
            en ? 'Pay insurance' : 'Bayar asuransi',
            date: '2027-01-15',
            every: 1,
            period: 'year',
            fixed: true,
            payment: {'category': 'insurance', 'total_amount': '1250000.000', 'currency': 'IDR'},
          ),
        ];
        await launch(tester, server, at: at, size: size, saved: {'language': language, 'theme': theme.name}, now: _now);
        if (name.startsWith('complete-payment')) {
          await tapVisible(tester, find.widgetWithText(TextButton, en ? 'Payment' : 'Pembayaran'));
          await tester.enterText(find.byType(TextField).at(1), en ? '1,250,000' : '1.250.000');
          await tapVisible(tester, find.widgetWithText(TextButton, en ? 'Repeats' : 'Berulang'));
          await tester.enterText(find.byType(TextField).at(3), '12');
          await tester.pumpAndSettle();
        }
        if (at.contains('/maintenance') || name == 'complete-waiting') {
          if (name == 'complete-waiting') {
            server.reachable = false;
            await tapVisible(tester, find.text('Oil change'));
            await tapVisible(tester, find.widgetWithText(TextButton, 'Log this work'));
            await tapVisible(tester, find.widgetWithText(TextButton, 'Save visit'));
            await tester.pump(const Duration(seconds: 5));
            await tester.pumpAndSettle();
          } else {
            await tester.enterText(find.byType(TextField).first, 'Oil change');
            await tester.enterText(find.byType(TextField).at(2), '19,500');
          }
          await tester.pumpAndSettle();
        }
        if (name == 'complete-earlier') {
          await tapVisible(tester, find.byType(DateField));
          await tapVisible(tester, find.descendant(of: find.byType(DatePickerDialog), matching: find.text('20')));
          await tapVisible(tester, find.text('OK'));
          await tapVisible(tester, find.byType(TickRow).first);
          await tapVisible(tester, find.widgetWithText(TextButton, 'Save visit'));
        }
        if (at.contains('/expense')) {
          await tester.enterText(find.byType(TextField).first, en ? '1,250,000' : '1.250.000');
          await tapVisible(tester, find.byType(DropdownButton<ExpenseCategory>));
          await tapVisible(tester, find.text(en ? 'Insurance' : 'Asuransi').last);
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/attachments.html.
    for (final (name, size, language) in const [
      ('files-form', Size(412, 1010), 'en'),
      ('files-form-id-280', Size(280, 1130), 'id'),
      ('files-form-wide', Size(1180, 960), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final storage = FakeStorage();
        await launch(
          tester,
          FakeServer(signedIn: true, vehicles: [xsr]),
          at: '/odometer',
          size: size,
          storage: storage,
          saved: {'language': language, 'theme': theme.name},
          now: _now,
        );
        await tester.enterText(find.byType(TextField).first, language == 'en' ? '18,742' : '18.742');
        page.nextFiles = [
          picked('bengkel.jpg', receipt),
          picked('invoice-4471.pdf', smallPdf),
          picked('notes.docx', Uint8List(3)),
        ];
        await tapVisible(tester, find.descendant(of: find.byType(AddFiles), matching: find.byType(ActionButton)).last);
        if (name == 'files-form') {
          storage.room = 0;
          await tapVisible(tester, find.byType(ActionButton).last);
        }
        await showPhotos(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    for (final (name, at, size, language) in const [
      ('files-history', '/history', Size(412, 844), 'en'),
      ('files-record', '/history/record?record=1', Size(412, 844), 'en'),
      ('files-record-id-280', '/history/record?record=1', Size(280, 844), 'id'),
      ('files-record-wide', '/history/record?record=1', Size(1180, 720), 'en'),
      ('files-vehicle', '/vehicles/x', Size(412, 1500), 'en'),
      ('files-vehicle-id-280', '/vehicles/x', Size(280, 1700), 'id'),
      ('files-vehicle-wide', '/vehicles/x', Size(1180, 1400), 'en'),
      ('files-photo', '/vehicles/x/file?file=polis', Size(412, 844), 'en'),
      ('files-photo-wide', '/vehicles/x/file?file=polis', Size(1180, 720), 'en'),
      ('files-pdf', '/history/record/file?record=1&file=invoice', Size(412, 844), 'en'),
      ('files-pdf-id-280', '/history/record/file?record=1&file=invoice', Size(280, 844), 'id'),
      ('files-away', '/vehicles/x/file?file=pajak', Size(412, 844), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server = FakeServer(
          signedIn: true,
          vehicles: [avanza, xsr],
          records: [
            readingRecord('1', at: local(12, 29, 14, 5), value: '18742.0', notes: 'Before the Bandung trip'),
            readingRecord('2', vehicle: 'a', at: local(12, 14, 8, 20), value: '48612.0'),
          ],
        );
        server.attachments = [
          attachment('bengkel', 'bengkel.jpg', record: '1', size: 2516582),
          attachment('invoice', 'invoice-4471.pdf', record: '1', size: 421888),
          attachment('stnk', 'STNK XSR 155.pdf', size: 421888),
          attachment('polis', 'polis.jpg', size: 2516582),
          attachment('pajak', 'pajak-2026.jpg', size: 1153434),
        ];
        server.contents.addAll({'bengkel': receipt, 'polis': receipt, 'invoice': smallPdf});
        final storage = FakeStorage();
        // Opened here once, so two photos are on this device.
        for (final file in [
          if (!name.startsWith('files-vehicle')) ...['bengkel', 'polis'],
        ]) {
          await launch(tester, server, storage: storage, at: '/vehicles/x/file?file=$file', now: _now);
          await tester.tap(find.byType(RoundButton).first);
          await settle(tester);
          await tester.pumpWidget(const SizedBox());
        }
        await launch(
          tester,
          server,
          storage: storage,
          at: at,
          size: size,
          saved: {'language': language, 'theme': theme.name},
          now: _now,
          pages: [receipt, receipt, receipt],
        );
        if (name.startsWith('files-vehicle')) {
          // One waits for the server, and one did not fit on this device.
          server.attachmentsReachable = false;
          storage.room = smallPdf.length;
          page.nextFiles = [picked('asuransi.pdf', smallPdf), picked('ktp.jpg', receipt)];
          await tapVisible(
            tester,
            find.descendant(of: find.byType(AddFiles), matching: find.byType(ActionButton)).last,
          );
          tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
          await tester.pumpAndSettle();
        }
        if (name == 'files-record') {
          await tapVisible(tester, find.descendant(of: find.byType(FileRow).first, matching: find.byType(RoundButton)));
        }
        if (name == 'files-away') {
          server.reachable = false;
          await tapVisible(tester, find.byType(ActionButton).last);
        }
        await showPhotos(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/meter-changes.html.
    for (final (name, size, language) in const [
      ('', Size(412, 844), 'en'),
      ('-id-280', Size(280, 900), 'id'),
      ('-wide', Size(1180, 720), 'en'),
    ]) {
      final saved = {'language': language, 'theme': theme.name};
      Future<void> golden(String screen) =>
          expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$screen$name-${theme.name}.png'));
      final early = [
        readingRecord('5', vehicle: 'a', at: local(11, 2, 7, 30), value: '48204.0'),
        readingRecord('3', vehicle: 'a', at: local(11, 30, 17, 41), value: '48612.0'),
      ];

      testWidgets('a contradicted reading and a replacement$name, ${theme.name}', (tester) async {
        final server = FakeServer(signedIn: true, vehicles: [avanza], records: early);
        final then = DateTime(2026, 11, 12, 9, 15);
        await launch(tester, server, at: '/odometer', size: size, saved: saved, now: then);
        await tester.enterText(find.byType(TextField).first, '4841');
        await tapVisible(tester, find.byType(ActionButton).last);
        await golden('meter-warning');
        await tapVisible(tester, find.widgetWithText(TextButton, language == 'en' ? 'Replaced' : 'Diganti'));
        await tester.pumpAndSettle();
        await golden('meter-replaced');
      });

      for (final (screen, at) in [('meter-home', '/'), ('meter-timeline', '/history')]) {
        testWidgets('$screen$name, ${theme.name}', (tester) async {
          final records = [
            ...early,
            readingRecord('4', vehicle: 'a', at: local(11, 12, 9, 15), value: '4841.0'),
            readingRecord('2', vehicle: 'a', at: local(12, 14, 8, 20), value: '12.0'),
            readingRecord(
              '1',
              vehicle: 'a',
              at: local(12, 29, 14, 5),
              value: '40.0',
              change: 'replacement',
              end: '312.0',
            ),
          ];
          final server = FakeServer(signedIn: true, vehicles: [avanza], records: records);
          await launch(tester, server, at: at, size: size, saved: saved, now: _now);
          await golden(screen);
        });
      }
    }
    testWidgets('settings on the narrowest phone in Indonesian, ${theme.name}', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true),
        at: '/settings',
        size: const Size(280, 1400),
        saved: {'language': 'id', 'theme': theme.name},
      );
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/settings-id-280-${theme.name}.png'));
    });

    // Compare these with docs/design/settings.html.
    for (final (name, locked, size, language) in const [
      ('garage-settings', false, Size(412, 844), 'en'),
      ('garage-settings-locked', true, Size(412, 844), 'en'),
      ('garage-settings-id-280', true, Size(280, 844), 'id'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final server = FakeServer(signedIn: true)..garage['currency_locked'] = locked;
        await launch(
          tester,
          server,
          at: '/settings/garage',
          size: size,
          saved: {'language': language, 'theme': theme.name},
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/conflicts.html.
    for (final (name, size, language) in const [
      ('conflicts', Size(412, 1300), 'en'),
      ('conflicts-id-280', Size(280, 1500), 'id'),
      ('conflicts-wide', Size(1180, 960), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        const account = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';
        const garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
        final storage = FakeStorage();
        final store = LocalStore(storage.open, account);
        final files = AttachmentStore(store, storage.openFiles(account), budget: 10 * 1024 * 1024);
        await files.addRecord(
          NewReading(
            clientId: 'refused-arch',
            garageId: garage,
            vehicleId: 'v',
            occurredAt: DateTime(2026, 12, 29, 8, 15),
            value: Decimal.parse('40500'),
            unit: DistanceUnit.km,
            km: Decimal.parse('40500'),
          ),
          [NewFile(name: 'receipt-pump.pdf', kind: AttachmentKind.pdf, bytes: smallPdf)],
        );
        await store.close();
        Map<String, Object?> fuelRow(String id, String at) => {
          'id': 'server-$id',
          'garage_id': garage,
          'vehicle_id': 'a',
          'client_id': id,
          'record_type': 'fuel',
          'occurred_at': at,
          'description': '',
          'notes': '',
          'total_amount': '250000.000',
          'currency': 'IDR',
          'author_id': account,
          'version': 1,
          'created_at': at,
          'updated_at': at,
          'completes': null,
          'fuel': {
            'unit': 'litre',
            'volume': '25.000',
            'unit_price': '10000.000',
            'grade': 'Pertalite',
            'station': 'SPBU Senayan',
            'fill': 'full',
            'missed': false,
            'calculated': 'none',
          },
          'charging': null,
          'expense': null,
          'maintenance': null,
          'note': null,
          'reading': {
            'entered_value': '48201.0',
            'entered_unit': 'km',
            'odometer_km': '48201.0',
            'meter_change': 'none',
            'meter_end_value': null,
          },
        };
        final server =
            FakeServer(
                signedIn: true,
                vehicles: [avanza, vario],
                records: [fuelRow('f1', local(12, 29, 13, 25)), fuelRow('f2', local(12, 29, 13, 29))],
              )
              ..attachments = [attachment('att-1', 'pump.jpg', vehicle: 'a', record: 'f1')]
              ..refusals['POST readings'] = (
                409,
                {'code': 'vehicle_archived', 'detail': 'Archived', 'field_errors': {}},
              );
        await launch(
          tester,
          server,
          storage: storage,
          at: '/attention',
          size: size,
          saved: {'language': language, 'theme': theme.name},
          now: _now,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/history.html.
    for (final (name, size, language, expandFilters) in const [
      ('history-timeline', Size(412, 980), 'en', false),
      ('history-timeline-id-280', Size(280, 1180), 'id', true),
      ('history-timeline-wide', Size(1180, 820), 'en', false),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        const account = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';
        const garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
        final vario160 = vehicle('v160', 'Vario 160', type: 'motorcycle');
        final records = [
          {
            ...readingRecord('h-fuel', vehicle: 'a', at: local(12, 29, 14, 5), value: '48612.0'),
            'record_type': 'fuel',
            'total_amount': '250000.000',
            'currency': 'IDR',
            'fuel': {
              'unit': 'litre',
              'volume': '19.230',
              'unit_price': '13000.000',
              'grade': 'Pertamax',
              'station': 'SPBU Senayan',
              'fill': 'full',
              'missed': false,
              'calculated': 'none',
            },
          },
          {
            ...readingRecord('h-maint', vehicle: 'x', at: local(12, 18, 10, 15), value: '18742.0'),
            'record_type': 'maintenance',
            'description': 'Oil change',
            'total_amount': '325000.000',
            'currency': 'IDR',
            'maintenance': {
              'category': 'service',
              'workshop': 'Bengkel Utama',
              'tags': ['routine', 'warranty'],
              'items': [
                {'description': 'Engine oil', 'amount': '225000.000'},
              ],
            },
          },
          {
            ...readingRecord('h-exp', vehicle: 'v160', at: local(12, 15, 16, 20)),
            'record_type': 'expense',
            'reading': null,
            'total_amount': '170000.000',
            'currency': 'IDR',
            'expense': {'category': 'tolls', 'label': 'Trans-Java'},
          },
          {
            ...readingRecord('h-chg', vehicle: 'i', at: local(12, 12, 20, 30), value: '9410.0'),
            'record_type': 'charging',
            'total_amount': '45000.000',
            'currency': 'IDR',
            'charging': {'location': 'home', 'energy_kwh': '25.000', 'power_kw': '7.400', 'current': 'ac'},
          },
          readingRecord(
            'h-nov-read',
            vehicle: 'x',
            at: local(11, 30, 17, 41),
            value: '18204.0',
            notes: 'Before the Bandung trip',
          ),
          readingRecord('h-arch-dec', vehicle: 'v', at: local(12, 2, 7, 12), value: '40000.0'),
        ];
        final server = FakeServer(signedIn: true, vehicles: [avanza, xsr, vario160, ioniq, vario], records: records)
          ..attachments = [attachment('att-h1', 'receipt.jpg', vehicle: 'x', record: 'h-maint', size: 2048)];
        final onlineStorage = FakeStorage();
        await launch(tester, server, storage: onlineStorage, at: '/history', now: _now);
        final saved = {...page.savedPreferences, 'language': language, 'theme': theme.name};
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          final offlineStore = LocalStore(onlineStorage.open, account);
          await offlineStore.addRecord(
            NewRecord(
              clientId: 'h-pending-note',
              garageId: garage,
              vehicleId: 'a',
              occurredAt: DateTime(2026, 12, 28, 8, 30),
              notes: 'Check tire tread before trip',
              note: const Note(tags: ['tires']),
            ),
          );
          await offlineStore.close();
        });
        server.recordsReachable = false;
        await launch(tester, server, storage: onlineStorage, at: '/history', size: size, saved: saved, now: _now);
        if (expandFilters) {
          await tapVisible(tester, find.widgetWithText(TextButton, language == 'en' ? 'Filters' : 'Filter'));
          tester
              .state<ScrollableState>(
                find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
              )
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }

    // Compare these with docs/design/stats.html.
    for (final (name, size, language) in const [
      ('stats-distance', Size(412, 1120), 'en'),
      ('stats-distance-id-280', Size(280, 1280), 'id'),
      ('stats-distance-wide', Size(1180, 820), 'en'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final archivedVario = {
          ...vario,
          'purchased_at': '2026-01-01',
          'sold_at': '2026-09-30',
          'archived_at': '2026-10-01T00:00:00Z',
        };
        final server = FakeServer(
          signedIn: true,
          vehicles: [avanza, xsr, archivedVario],
          records: [
            readingRecord('a1', vehicle: 'a', at: local(6, 15, 8, 0), value: '45000.0'),
            readingRecord('a2', vehicle: 'a', at: local(8, 15, 8, 0), value: '46200.0'),
            readingRecord(
              'a3',
              vehicle: 'a',
              at: local(10, 15, 8, 0),
              value: '0.0',
              change: 'replacement',
              end: '47000.0',
            ),
            readingRecord('a4', vehicle: 'a', at: local(11, 10, 9, 0), value: '4841.0'),
            readingRecord('a5', vehicle: 'a', at: local(12, 29, 14, 0), value: '1240.0'),
            readingRecord('x1', vehicle: 'x', at: local(7, 4, 8, 0), value: '12000.0'),
            readingRecord('x2', vehicle: 'x', at: local(10, 1, 8, 0), value: '12850.0'),
            readingRecord('x3', vehicle: 'x', at: local(12, 27, 8, 0), value: '13450.0'),
          ],
        );
        await launch(
          tester,
          server,
          at: '/stats',
          size: size,
          saved: {'language': language, 'theme': theme.name},
          now: _now,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }
  }
}
