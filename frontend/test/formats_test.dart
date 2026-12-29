import 'dart:convert';
import 'dart:io';

import 'dart:ui';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/core/l10n/formats.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/settings/domain/about.dart';

Decimal d(String value) => Decimal.parse(value);

/// The formats join a number and its unit with a no-break space. Tests read better without it.
String? plain(String? text) => text?.replaceAll('\u00a0', ' ');

void main() {
  const en = Formats('en', Units()), id = Formats('id', Units());
  const imperial = Units(distance: DistanceUnit.mi, volume: VolumeUnit.gallon);
  const enMiles = Formats('en', imperial), idMiles = Formats('id', imperial);

  test('rupiah has no decimals and groups by language', () {
    for (final (amount, inEnglish, inIndonesian) in [
      ('3064000', 'Rp 3,064,000', 'Rp 3.064.000'),
      ('0', 'Rp 0', 'Rp 0'),
      ('999', 'Rp 999', 'Rp 999'),
      ('1000', 'Rp 1,000', 'Rp 1.000'),
      ('1660.5', 'Rp 1,661', 'Rp 1.661'),
      ('1660.49', 'Rp 1,660', 'Rp 1.660'),
      ('-50000', '−Rp 50,000', '−Rp 50.000'),
      ('-0.4', 'Rp 0', 'Rp 0'),
      ('9007199254740993', 'Rp 9,007,199,254,740,993', 'Rp 9.007.199.254.740.993'),
    ]) {
      expect(plain(en.money(d(amount), 'IDR')), inEnglish);
      expect(plain(id.money(d(amount), 'IDR')), inIndonesian);
    }
  });

  test('other currencies keep their own decimals and exact cents', () {
    expect(en.money(d('1234.5'), 'USD'), r'$1,234.50');
    expect(id.money(d('1234.5'), 'USD'), r'$1.234,50');
    expect(en.money(d('1.005'), 'USD'), r'$1.01', reason: 'binary floating point would give 1.00');
    expect(en.money(d('-0.01'), 'USD'), r'−$0.01');
    expect(en.money(d('1500'), 'JPY'), '¥1,500');
    expect(plain(en.money(d('12.3'), 'MYR')), 'RM 12.30');
  });

  test('distance, volume and energy follow the chosen units', () {
    expect(plain(en.distance(d('18742'))), '18,742 km');
    expect(plain(id.distance(d('18742'))), '18.742 km');
    expect(plain(enMiles.distance(d('1.609344'))), '1 mi');
    expect(plain(idMiles.distance(d('160934.4'))), '100.000 mi');
    expect(plain(id.distance(d('12.34'), places: 1)), '12,3 km');
    expect(plain(en.distance(Decimal.zero)), '0 km');
    expect(plain(en.distance(d('-120'))), '−120 km');
    expect(plain(en.distance(d('9999999'))), '9,999,999 km');

    expect(plain(id.volume(d('3.257'))), '3,26 L');
    expect(plain(en.volume(d('40.00'))), '40 L');
    expect(plain(enMiles.volume(d('3.785411784'))), '1 gal');
    expect(plain(idMiles.volume(d('40'))), '10,57 gal');

    expect(plain(id.energy(d('38.4'))), '38,4 kWh');
    expect(plain(idMiles.energy(d('38.4'))), '38,4 kWh', reason: 'charging has one unit');
  });

  test('rates divide in the chosen units', () {
    expect(plain(id.fuelEfficiency(d('454'), d('10'))), '45,4 km/L');
    expect(plain(enMiles.fuelEfficiency(d('454'), d('10'))), '106.8 mi/gal');
    expect(plain(en.fuelEfficiency(d('400'), d('10'))), '40.0 km/L');
    expect(plain(id.chargingEfficiency(d('295'), d('50'))), '5,9 km/kWh');
    expect(plain(id.costPerDistance(d('1000000'), 'IDR', d('1000'))), 'Rp 1.000/km');
    expect(plain(idMiles.costPerDistance(d('1000000'), 'IDR', d('1000'))), 'Rp 1.609/mi');
    expect(plain(en.costPerDistance(d('120'), 'USD', d('1000'))), r'$0.12/km');
    expect(plain(id.costPerDistance(Decimal.zero, 'IDR', d('1000'))), 'Rp 0/km', reason: 'a recorded zero is a value');
  });

  test('a rate without distance or fuel is missing, never zero', () {
    for (final none in ['0', '-5']) {
      expect(id.costPerDistance(d('50000'), 'IDR', d(none)), isNull);
      expect(id.fuelEfficiency(d('100'), d(none)), isNull);
      expect(id.chargingEfficiency(d('100'), d(none)), isNull);
    }
  });

  test('dates follow the language', () async {
    await initializeDateFormatting();
    expect(const Formats('en', Units()).date('2022-05-14'), 'May 14, 2022');
    expect(const Formats('id', Units()).date('2022-05-14'), '14 Mei 2022');
    expect(isoDay(DateTime(2022, 5, 4)), '2022-05-04');
  });

  test('typed numbers are read in the language, and never guessed', () {
    const cases = {
      '12': ('12', '12'),
      ' 1 234 ': ('1234', '1234'),
      '251,900,000': ('251900000', null),
      '251.900.000': (null, '251900000'),
      '251,900,000.125': ('251900000.125', null),
      '251.900.000,125': (null, '251900000.125'),
      // Three digits after a separator are a group in one language and a fraction in the other.
      '1,500': ('1500', '1.500'),
      '1.500': ('1.500', '1500'),
      // One or two can only be a fraction.
      '45.5': ('45.5', '45.5'),
      '45,5': ('45.5', '45.5'),
      '1000,500': (null, '1000.500'),
      '1,50,000': (null, null),
      '-5': (null, null),
      '1e5': (null, null),
      '.5': (null, null),
      '5.': (null, null),
      'twelve': (null, null),
      '': (null, null),
    };
    for (final MapEntry(key: typed, value: (en, id)) in cases.entries) {
      for (final (language, expected) in [('en', en), ('id', id)]) {
        final value = Formats(language, const Units()).read(typed);
        expect(value, expected == null ? isNull : d(expected), reason: '"$typed" in $language');
      }
    }
  });

  test('what a field shows is read back as the same value', () {
    for (final language in ['en', 'id']) {
      final formats = Formats(language, const Units());
      for (final value in ['0', '12', '1500', '1.5', '1.125', '251900000.125', '99999999999999.999']) {
        expect(formats.read(formats.write(d(value))), d(value), reason: '$value in $language');
      }
      final american = Formats(language, const Units(distance: DistanceUnit.mi, volume: VolumeUnit.gallon));
      for (final miles in [0, 1, 7, 10000, 123456]) {
        final km = american.toKm(Decimal.fromInt(miles));
        expect(american.read(american.writeDistance(km)), Decimal.fromInt(miles));
      }
      for (final gallons in ['13', '13.2', '3.17']) {
        expect(american.read(american.writeVolume(american.toLitres(d(gallons)))), d(gallons));
      }
    }
  });

  test('every icon parses and stays on its 24 grid', () {
    for (final icon in SignalIcons.values) {
      // The bounds of a curve include its control points, so walk along the line instead.
      final points = [
        for (final metric in icon.path.computeMetrics())
          for (var at = 0.0; at <= metric.length; at += .5) metric.getTangentForOffset(at)!.position,
      ];
      expect(points, isNotEmpty, reason: icon.name);
      for (final point in points) {
        expect(const Rect.fromLTRB(1, 1, 23, 23).contains(point), isTrue, reason: '${icon.name} at $point');
      }
    }
    expect(() => parsePath('M0 0Q1 1 2 2'), throwsFormatException);
  });

  test('About matches the repository license and the released version', () {
    String flat(String text) => text.split(RegExp(r'\s+')).join(' ').trim();
    expect(flat(File('../LICENSE').readAsStringSync()), 'MIT License ${mitLicense.join(' ')}');
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $appVersion\n'));
  });

  group('odometer readings', () {
    final examples =
        ((jsonDecode(File('../fixtures/calculations/odometer_km.json').readAsStringSync())
                    as Map<String, Object?>)['examples']!
                as List<Object?>)
            .cast<Map<String, Object?>>();

    test('convert to kilometres exactly as the server does', () {
      for (final example in examples) {
        final formats = Formats('en', Units(distance: DistanceUnit.values.byName(example['unit']! as String)));
        final km = formats.readingToKm(Decimal.parse(example['value']! as String));
        expect(km.toStringAsFixed(1), example['km'], reason: '$example');
      }
    });

    test('come back as they were entered, and otherwise to a tenth', () {
      const km = Formats('en', Units()), mi = Formats('id', Units(distance: DistanceUnit.mi));
      final entered = Decimal.parse('10000'), canonical = Decimal.parse('16093.4');
      expect(mi.odometerText(mi.odometer(entered, DistanceUnit.mi, canonical)), '10.000\u00a0mi');
      expect(km.odometerText(km.odometer(entered, DistanceUnit.mi, canonical)), '16,093.4\u00a0km');
      expect(
        mi.odometerText(mi.odometer(Decimal.parse('5000'), DistanceUnit.km, Decimal.parse('5000'))),
        '3.106,9\u00a0mi',
      );
      expect(km.odometerText(Decimal.zero), '0\u00a0km');
    });
  });

  test('a moment reads naturally and uses only letters the bundled font has', () {
    final at = DateTime(2026, 12, 29, 14, 5);
    expect(const Formats('en', Units()).moment(at), 'Dec 29, 2026 2:05\u00a0PM');
    expect(const Formats('id', Units()).moment(at), '29 Des 2026 14.05');
    expect(const Formats('id', Units()).month(at), 'Desember 2026');
  });

  test('file sizes stay short and are never zero', () {
    const units = Units();
    const en = Formats('en', units), id = Formats('id', units);
    expect(en.fileSize(1), '1\u00a0KB');
    expect(en.fileSize(412 * 1024), '412\u00a0KB');
    expect(en.fileSize(1024 * 1024), '1.0\u00a0MB');
    expect(id.fileSize(2516582), '2,4\u00a0MB');
    expect(en.fileSize(15 * 1024 * 1024), '15.0\u00a0MB');
  });
}
