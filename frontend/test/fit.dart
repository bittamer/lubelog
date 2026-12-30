import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/page_body.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/sheet.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show ExpenseCategory, MeterChange;
import 'package:odometrix/features/attachments/presentation/add_files.dart';
import 'package:odometrix/features/attachments/presentation/file_row.dart';
import 'package:odometrix/features/care/presentation/reminder_sheet.dart';
import 'package:odometrix/features/history/presentation/history_screen.dart';

import 'support.dart';

// A form works out the next one, which only a real ID allows.
const _repeat = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0301', _pay = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0303';

const everyPage = [
  '/',
  '/history',
  '/care',
  '/care/reminder?reminder=soon',
  '/care/edit?reminder=soon',
  '/care/edit?reminder=soon&only=due',
  '/care/new-reminder',
  '/history/new-reminder?note=note1',
  '/care/reminder?reminder=$_repeat',
  '/care/reminder?reminder=paused',
  '/care/reminder?reminder=$_pay',
  '/care/edit?reminder=$_pay',
  '/care/maintenance?vehicle=l',
  '/care/expense?vehicle=l',
  '/care/edit?reminder=$_repeat',
  '/care/edit?reminder=$_repeat&only=due',
  '/history/new-reminder?visit=maint1&logged=1',
  '/stats',
  '/settings',
  '/settings/garage',
  '/settings/about',
  '/settings/sessions',
  '/settings/notifications',
  '/settings/sessions/confirm',
  '/add',
  '/odometer',
  '/history/odometer',
  '/history/record?record=one',
  '/history/export',
  '/stats/export',
  '/vehicles/v/history/export',
  '/care/sync',
  '/attention',
  '/history/choose-vehicle',
  '/vehicles',
  '/vehicles/l',
  '/vehicles/v/history',
  '/vehicles/l/edit',
  '/vehicles/l/file?file=long',
  '/vehicles/l/delete',
  '/vehicles/new',
];

final _long = vehicle(
  'l',
  'Mitsubishi Xpander Cross Premium 2024',
  powertrain: 'plug_in_hybrid',
  more: {
    'make': 'Mitsubishi Motors Krama Yudha Indonesia',
    'model': 'Xpander Cross Premium CVT Two Tone',
    'year': 2024,
    'license_plate': 'AB 1234 XYZ',
    'vin': 'MK2NCXTATNN0000000000000000000000',
    'fuel_tank_litres': '45.00',
    'battery_capacity_kwh': '13.80',
    'notes': 'Kunci cadangan di laci.',
    'purchased_at': '2024-09-30',
    'purchase_price': '335900000.000',
    'purchase_currency': 'IDR',
    'purchase_odometer_km': 12,
    'sold_at': '2026-12-01',
    'sale_price': '278500000.000',
    'sale_currency': 'IDR',
    'sale_odometer_km': 48612,
  },
);

final _records = [
  readingRecord('one', vehicle: 'l', value: '9999999.9', notes: 'Sebelum perjalanan panjang ke Yogyakarta lewat tol'),
  readingRecord('drop', vehicle: 'l', at: '2026-12-13T01:20:00Z', value: '9999990.5'),
  readingRecord('odd', vehicle: 'l', at: '2026-12-12T01:20:00Z', value: '5.0'),
  readingRecord(
    'new',
    vehicle: 'l',
    at: '2026-12-11T01:20:00Z',
    value: '9999980.5',
    change: 'replacement',
    end: '9999999.9',
  ),
  readingRecord('two', vehicle: 'v', at: '2026-09-14T01:20:00Z', value: '12345.6', unit: 'mi', km: '19868.3'),
  {
    ...readingRecord('fuel1', vehicle: 'l', at: '2026-12-10T01:20:00Z', value: '9999970.0'),
    'record_type': 'fuel',
    'total_amount': '350000.000',
    'currency': 'IDR',
    'fuel': {
      'unit': 'litre',
      'volume': '25.000',
      'unit_price': '14000.000',
      'grade': 'Pertamax Turbo',
      'station': 'SPBU Yogyakarta Utara',
      'fill': 'full',
      'missed': false,
      'calculated': 'none',
    },
  },
  {
    ...readingRecord('maint1', vehicle: 'l', at: '2026-12-09T01:20:00Z', value: '9999960.0'),
    'record_type': 'maintenance',
    'description': 'Servis berkala 40.000 km',
    'total_amount': '1250000.000',
    'currency': 'IDR',
    'maintenance': {
      'category': 'service',
      'workshop': 'Bengkel Resmi Yogyakarta',
      'tags': ['servis', 'garansi'],
      'items': [
        {'description': 'Ganti oli mesin', 'amount': '450000.000'},
      ],
    },
  },
  {
    ...readingRecord('exp1', vehicle: 'l', at: '2026-12-08T01:20:00Z'),
    'record_type': 'expense',
    'reading': null,
    'total_amount': '175000.000',
    'currency': 'IDR',
    'expense': {'category': 'registration_tax', 'label': 'Pajak tahunan'},
  },
  {
    ...readingRecord('chg1', vehicle: 'l', at: '2026-12-07T01:20:00Z'),
    'record_type': 'charging',
    'reading': null,
    'total_amount': '42500.000',
    'currency': 'IDR',
    'charging': {'location': 'public', 'energy_kwh': '17.000', 'power_kw': '22.000', 'current': 'dc'},
  },
  {
    ...readingRecord('note1', vehicle: 'l', at: '2026-12-06T01:20:00Z', notes: 'Rem depan mulai berbunyi saat hujan'),
    'record_type': 'note',
    'reading': null,
    'note': {
      'tags': ['rem', 'hujan'],
      'related_id': null,
    },
  },
];

final _reminders = [
  reminder('over', 'Perpanjang STNK dan bayar pajak tahunan di Samsat Yogyakarta', vehicle: 'l', date: '2020-01-01'),
  reminder(
    'soon',
    'Ganti minyak rem dan periksa kampas',
    vehicle: 'l',
    date: '2099-12-31',
    km: '9999999.9',
    snoozed: '2099-12-30',
    notes: 'Rem depan mulai berbunyi saat hujan',
  ),
  reminder('later', 'Uji emisi', vehicle: 'l', date: '2099-12-31'),
  reminder('plan', 'Periksa bunyi rem depan', vehicle: 'l'),
  reminder(
    _repeat,
    'Servis berkala dan ganti oli mesin',
    vehicle: 'l',
    date: '2099-12-31',
    km: '9999999.9',
    every: 12,
    far: '9999999.9',
    fixed: true,
    warnDays: 999,
    warnKm: '9999999.9',
  ),
  reminder(
    _pay,
    'Bayar asuransi kendaraan tahunan di Yogyakarta',
    vehicle: 'l',
    date: '2099-12-31',
    every: 1,
    period: 'year',
    fixed: true,
    payment: {
      'category': 'registration_tax',
      'label': 'Pajak tahunan di Samsat Yogyakarta',
      'total_amount': '99999999999999.000',
      'currency': 'IDR',
    },
  ),
  reminder('waits', 'Rotasi ban', vehicle: 'l', far: '10000.0'),
  reminder('paused', 'Ganti minyak rem', vehicle: 'l', date: '2099-12-31', every: 24, paused: '2026-12-01T00:00:00Z'),
];

/// Pages that look different once the server is gone.
const _offlinePages = [
  '/',
  '/history',
  '/care',
  '/stats',
  '/history/sync',
  '/vehicles',
  '/vehicles/v',
  '/vehicles/v/history',
];

/// Test every page and sheet at [widths]. The files that call this run side by side.
void testFit(List<double> widths) {
  final signIn = [
    for (final mode in ['local', 'hybrid', 'oidc']) (mode, '/sign-in'),
    ('oidc', '/auth/recovery?token=t'),
    ('oidc', '/auth/recovery'),
  ];
  for (final width in widths) {
    testWidgets('signing in and recovering fit ${width.toInt()} px', (tester) async {
      for (final language in ['en', 'id']) {
        for (final (mode, at) in signIn) {
          for (final scale in [1.0, 2.0]) {
            final saved = {'language': language, 'theme': 'light'};
            await launch(
              tester,
              FakeServer(mode: mode),
              size: Size(width, 640),
              textScale: scale,
              at: at,
              saved: saved,
            );
            for (final button in find.byType(TextButton).evaluate()) {
              expect(button.size!.height, greaterThanOrEqualTo(46), reason: '$at in $language');
              expect(button.size!.width, lessThanOrEqualTo(width));
            }
            await tester.pumpWidget(const SizedBox());
          }
        }
      }
    });
  }

  for (final width in widths) {
    testWidgets('opening without the server fits ${width.toInt()} px', (tester) async {
      for (final language in ['en', 'id']) {
        for (final scale in [1.0, 2.0]) {
          for (final here in [true, false]) {
            final server = FakeServer(signedIn: true, vehicles: [_long, xsr, vario], records: _records)
              ..garageReachable = here;
            final storage = FakeStorage();
            await launch(tester, server, size: Size(width, 640), textScale: scale, storage: storage);
            final account = {'account': page.savedPreferences['account']!, 'language': language, 'theme': 'light'};
            server.reachable = false;
            for (final (at, now) in [
              for (final at in _offlinePages) (at, DateTime.now()),
              ('/', DateTime.now().add(const Duration(days: 31))), // The copy is locked.
            ]) {
              await tester.pumpWidget(const SizedBox());
              await launch(
                tester,
                server,
                size: Size(width, 640),
                textScale: scale,
                storage: storage,
                at: at,
                now: now,
                saved: account,
                storageKept: false,
              );
              for (final button in find.byType(TextButton).evaluate()) {
                expect(button.size!.height, greaterThanOrEqualTo(46), reason: '$at in $language');
                expect(button.size!.width, lessThanOrEqualTo(width));
              }
            }
            await tester.pumpWidget(const SizedBox());
          }
        }
      }
    });
  }

  // Every page and sheet, in both languages. An overflow throws here too.
  for (final width in widths) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('the shell fits ${width.toInt()} px at ${scale}x text', (tester) async {
        for (final language in ['en', 'id']) {
          for (final at in everyPage) {
            // One record waits and is then refused, so its reason is on the page too.
            final storage = FakeStorage();
            await saveOffline(storage, '9999999.9', vehicle: 'l');
            await launch(
              tester,
              FakeServer(signedIn: true, vehicles: [_long, if (at != '/') xsr, vario], records: _records)
                ..attachments = [
                  attachment('long', 'Nota servis besar 40.000 km bengkel resmi Yogyakarta.jpg', vehicle: 'l'),
                  attachment('short', 'invoice.pdf', vehicle: 'l', record: 'one', size: 15 * 1024 * 1024),
                ]
                ..contents['long'] = smallPhoto
                ..reminders = _reminders
                ..notifications.addAll({
                  'all_vehicles': false,
                  'vehicle_ids': ['l'],
                  'odometer_days': 30,
                  'odometer_from': '2020-01-01',
                  'ntfy_enabled': true,
                  'ntfy_failing': true,
                  'ntfy_server': 'https://notifikasi.keluarga-wulandari.example.com:8443',
                  'ntfy_topic': 'odometrix_k3v7x2q6m4c2t5wa',
                })
                ..refusals['POST readings'] = (
                  409,
                  {'code': 'vehicle_archived', 'detail': '', 'field_errors': <String, Object?>{}},
                ),
              size: Size(width, 640),
              textScale: scale,
              at: at,
              saved: {'language': language, 'theme': 'dark'},
              storage: storage,
            );
            // Saving nothing marks every field that is required.
            if (at.endsWith('/new')) {
              await tapVisible(tester, find.byType(ActionButton).last);
              for (var i = 0; i < 4; i++) {
                await tapVisible(tester, find.byType(Disclosure).at(i));
              }
            }
            if (at.contains('/odometer') || at == '/vehicles/l') {
              page.nextFiles = [
                picked('Faktur pajak kendaraan bermotor tahun 2026 lembar kedua.pdf', smallPdf),
                picked('catatan perjalanan panjang ke Yogyakarta.docx', Uint8List(3)),
              ];
              storage.room = 0;
              await tapVisible(
                tester,
                find.descendant(of: find.byType(AddFiles), matching: find.byType(ActionButton)).last,
              );
              storage.room = null;
            }
            // Every record sheet asks before it removes a file.
            if (at.startsWith('/history/record')) {
              await tapVisible(tester, find.descendant(of: find.byType(FileRow), matching: find.byType(RoundButton)));
            }
            // Exercise History filters (categories, tags, grades, and custom dates) at every width and scale.
            if (at == '/history') {
              final history = find.byType(HistoryScreen);
              await tapVisible(
                tester,
                find.descendant(
                  of: history,
                  matching: find.widgetWithText(TextButton, language == 'en' ? 'Filters' : 'Filter'),
                ),
              );
              await tapVisible(
                tester,
                find.descendant(
                  of: history,
                  matching: find.widgetWithText(TextButton, language == 'en' ? 'Maintenance' : 'Perawatan'),
                ),
              );
              await tapVisible(
                tester,
                find.descendant(
                  of: history,
                  matching: find.widgetWithText(TextButton, language == 'en' ? 'Expense' : 'Pengeluaran'),
                ),
              );
              await tapVisible(
                tester,
                find.descendant(
                  of: history,
                  matching: find.widgetWithText(TextButton, language == 'en' ? 'Custom' : 'Khusus'),
                ),
              );
            }
            // The most a reading can ask: a warning, a further field and what is wrong with it.
            if (at.endsWith('/odometer')) {
              await tapVisible(tester, find.byType(ActionButton).last);
              await tester.enterText(find.byType(TextField).first, '3');
              await tapVisible(tester, find.byType(ActionButton).last);
              expect(find.byType(Notice), findsWidgets);
              final changes = find.descendant(
                of: find.byType(SegmentedChoice<MeterChange>),
                matching: find.byType(TextButton),
              );
              await tapVisible(tester, changes.last);
              await tester.enterText(find.byType(TextField).at(1), '');
              await tapVisible(tester, find.byType(ActionButton).last);
            }
            if (at.startsWith('/care/edit') || at.endsWith('/new-reminder')) {
              await tester.enterText(find.byType(TextField).last, 'x');
              if (!at.endsWith('due')) await tester.enterText(find.byType(TextField).first, '');
              await tapVisible(tester, find.byType(ActionButton).last);
            }
            // A visit starts a schedule. Saving it half filled in marks what is wrong.
            if (at.contains('visit=')) {
              await tapVisible(tester, find.byType(Disclosure));
              for (final field in [1, 4, 5]) {
                await tester.enterText(find.byType(TextField).at(field), 'x');
              }
              await tapVisible(tester, find.byType(ActionButton).last);
              await tester.enterText(find.byType(TextField).at(1), '12');
              await tester.enterText(find.byType(TextField).at(2), '9999999.9');
              await tester.pumpAndSettle();
            }
            // Finishing, snoozing and deleting each ask something.
            if (at.endsWith('=paused')) {
              await tapVisible(tester, find.byType(ActionButton).last);
            } else if (at.startsWith('/care/reminder')) {
              final sheet = find.byType(ReminderSheet);
              final actions = find.descendant(of: sheet, matching: find.byType(ActionButton));
              // After the one that logs it, which leaves this page.
              await tapVisible(tester, actions.at(1));
              await tapVisible(tester, actions.last);
              await tapVisible(tester, actions.last);
              await tapVisible(tester, actions.last);
              await tapVisible(tester, find.descendant(of: sheet, matching: find.byType(ActionRow)).first);
            }
            // Both forms offer what they can complete, and ask about an earlier day.
            if (at == '/care/maintenance?vehicle=l') {
              await tester.enterText(find.byType(TextField).first, 'Servis berkala dan ganti oli mesin');
              await tester.enterText(find.byType(TextField).at(2), '9999999.9');
              await tester.pumpAndSettle();
              // Offered but not chosen, because it is far ahead. So a new schedule is offered as well.
              expect(find.byType(TickRow), findsNWidgets(2));
            }
            if (at == '/care/expense?vehicle=l') {
              await tapVisible(tester, find.byType(DropdownButton<ExpenseCategory>));
              await tapVisible(
                tester,
                find.text(language == 'en' ? 'Registration and tax' : 'Registrasi dan pajak').last,
              );
              await tapVisible(tester, find.byType(TickRow));
              expect(tester.widget<TickRow>(find.byType(TickRow)).value, isTrue);
            }
            // A choice adds a message to the Add sheet.
            if (at == '/add') await tapVisible(tester, find.byType(ActionRow).last);
            // Whatever can be tapped is tall enough for a thumb, and no wider than the window.
            for (final button in find.byType(TextButton).evaluate()) {
              final size = button.size!;
              expect(size.height, greaterThanOrEqualTo(46), reason: '$at in $language');
              expect(size.width, lessThanOrEqualTo(width));
            }
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    }
  }
}
