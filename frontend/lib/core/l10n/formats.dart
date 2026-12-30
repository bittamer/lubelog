import 'package:decimal/decimal.dart';
import 'package:decimal/intl.dart';
import 'package:intl/intl.dart';
import 'package:rational/rational.dart';

import 'units.dart';

/// The calendar day of [day], as the API writes it.
String isoDay(DateTime day) => DateFormat('yyyy-MM-dd', 'en').format(day);

/// Writes amounts and measurements for one language and one person's units.
///
/// Quantities arrive in kilometres, litres and kilowatt-hours. Values stay exact until the last
/// step, then round half away from zero. Rates return null when there is nothing to divide by, so
/// a gap in the records never reads as zero.
class Formats {
  const Formats(this.language, this.units);
  final String language;
  final Units units;

  static final _kmPerMile = DistanceUnit.kmPerMile.toRational();
  static final _litresPerGallon = Rational.parse('3.785411784');

  String get distanceUnit => units.distance.name;
  String get volumeUnit => units.volume == VolumeUnit.litre ? 'L' : 'gal';

  String money(Decimal amount, String currency) => _money(amount.toRational(), currency);

  /// A saved payment may carry finer precision than a rounded report.
  String exactMoney(Decimal amount, String currency) => _money(amount.toRational(), currency, precision: amount.scale);

  String distance(Decimal km, {int places = 0}) =>
      _measure(_distance(km), distanceUnit, minPlaces: places, places: places);

  String volume(Decimal litres) => _measure(_volume(litres), volumeUnit, places: 2);

  String energy(Decimal kwh) => _measure(kwh.toRational(), 'kWh', places: 2);

  /// The size of a file, such as 2.4 MB. Never zero, because an empty file cannot be attached.
  String fileSize(int bytes) {
    final kilobytes = Rational(BigInt.from(bytes), BigInt.from(1024));
    return bytes < 1024 * 1024
        ? _measure(kilobytes < Rational.one ? Rational.one : kilobytes, 'KB', places: 0)
        : _measure(kilobytes / Rational.fromInt(1024), 'MB', minPlaces: 1, places: 1);
  }

  /// A calendar date such as 14 Mar 2022, from the 2022-03-14 the API uses.
  String date(String iso) => DateFormat.yMMMd(language).format(DateTime.parse(iso));

  /// A date and time such as Dec 29, 2026 2:05 PM or 29 Des 2026 14.05, on this device's clock.
  String moment(DateTime at) => _spaced(DateFormat.yMMMd(language).add_jm().format(at.toLocal()));
  String month(DateTime at) => DateFormat.yMMMM(language).format(at.toLocal());

  /// A number for a text field. [read] turns it back into the same value.
  String write(Decimal value) => _number(value.toRational(), minPlaces: 0, places: value.scale);
  String writeDistance(int km) => _number(_distance(Decimal.fromInt(km)), minPlaces: 0, places: 0);
  String writeVolume(Decimal litres) => _number(_volume(litres), minPlaces: 0, places: 2);

  /// The number somebody typed, or null when it is not clearly one. Both separators are understood
  /// where only one reading makes sense, because phone keyboards rarely follow the app's language.
  Decimal? read(String typed) {
    final symbols = NumberFormat.decimalPattern(language).symbols;
    final (group, point) = (symbols.GROUP_SEP, symbols.DECIMAL_SEP);
    var text = typed.replaceAll(RegExp(r'\s'), '');
    final grouped = RegExp('^\\d{1,3}(${RegExp.escape(group)}\\d{3})+(?!\\d)');
    if (grouped.firstMatch(text) case final match?) {
      text = match[0]!.replaceAll(group, '') + text.substring(match.end);
    } else if (RegExp('^\\d+${RegExp.escape(group)}(\\d{1,2}|\\d{4,})\$').hasMatch(text)) {
      text = text.replaceFirst(group, point);
    }
    return RegExp('^\\d+(${RegExp.escape(point)}\\d+)?\$').hasMatch(text)
        ? Decimal.parse(text.replaceFirst(point, '.'))
        : null;
  }

  /// The largest reading the server keeps.
  static final largestReading = Decimal.parse('9999999.9');

  /// Where an odometer with seven digits starts again.
  static final largestRollover = Decimal.fromInt(10000000);

  /// What an odometer showed, for this person. A number entered in the same unit comes back exactly.
  /// Any other is converted from [km] and rounded to a tenth.
  Decimal odometer(Decimal entered, DistanceUnit unit, Decimal km) =>
      unit == units.distance ? entered : _tenths(_distance(km));

  String odometerText(Decimal reading) => _measure(reading.toRational(), distanceUnit, places: 1);

  /// A distance as an odometer would show it, to a tenth.
  String travelled(Decimal km) => _measure(_distance(km), distanceUnit, places: 1);

  /// Kilometres to a tenth from a reading in the chosen unit, exactly as the server converts it.
  Decimal readingToKm(Decimal reading) => _tenths(units.distance.toKm(reading).toRational());

  static Decimal _tenths(Rational value) => Decimal.fromBigInt((value * Rational.fromInt(10)).round()).shift(-1);

  /// Whole kilometres from a distance in the chosen unit, and litres from a volume in the chosen unit.
  int toKm(Decimal distance) =>
      (units.distance == DistanceUnit.km ? distance.toRational() : distance.toRational() * _kmPerMile).round().toInt();
  Decimal toLitres(Decimal volume) => units.volume == VolumeUnit.litre
      ? volume
      : Decimal.fromBigInt((volume.toRational() * _litresPerGallon * Rational.fromInt(100)).round()).shift(-2);

  String? costPerDistance(Decimal cost, String currency, Decimal km) {
    final rate = _rate(cost.toRational(), _distance(km));
    return rate == null ? null : '${_money(rate, currency)}/$distanceUnit';
  }

  String? fuelUnitPrice(Decimal amount, String currency, Decimal litres) {
    final rate = _rate(amount.toRational(), _volume(litres));
    return rate == null ? null : '${_money(rate, currency)}/$volumeUnit';
  }

  String? fuelEfficiency(Decimal km, Decimal litres) =>
      _efficiency(_rate(_distance(km), _volume(litres)), '$distanceUnit/$volumeUnit');

  String? chargingEfficiency(Decimal km, Decimal kwh) =>
      _efficiency(_rate(_distance(km), kwh.toRational()), '$distanceUnit/kWh');

  Rational _distance(Decimal km) => switch (units.distance) {
    DistanceUnit.km => km.toRational(),
    DistanceUnit.mi => km.toRational() / _kmPerMile,
  };

  Rational _volume(Decimal litres) => switch (units.volume) {
    VolumeUnit.litre => litres.toRational(),
    VolumeUnit.gallon => litres.toRational() / _litresPerGallon,
  };

  static Rational? _rate(Rational amount, Rational per) => per <= Rational.zero ? null : amount / per;

  String? _efficiency(Rational? rate, String unit) =>
      rate == null ? null : _measure(rate, unit, minPlaces: 1, places: 1);

  String _measure(Rational value, String unit, {int minPlaces = 0, required int places}) =>
      '${_number(value, minPlaces: minPlaces, places: places)}$_space$unit';

  String _money(Rational amount, String currency, {int precision = 0}) {
    final known = NumberFormat.simpleCurrency(locale: 'en', name: currency);
    final places = known.decimalDigits ?? 2;
    final symbol = known.currencySymbol;
    // A word such as Rp needs a gap. A sign such as $ does not.
    final gap = symbol.contains(RegExp(r'[A-Za-z]$')) ? _space : '';
    return _number(amount, minPlaces: places, places: precision > places ? precision : places, prefix: '$symbol$gap');
  }

  /// The minus goes in front of [prefix], and disappears when the value rounds to zero.
  String _number(Rational value, {required int minPlaces, required int places, String prefix = ''}) {
    final scaled = (value * Rational(BigInt.from(10).pow(places))).round();
    final digits = DecimalFormatter(
      NumberFormat.decimalPattern(language)
        ..minimumFractionDigits = minPlaces
        ..maximumFractionDigits = places,
    ).format(Decimal.fromBigInt(scaled.abs()).shift(-places));
    return '${scaled.isNegative ? '−' : ''}$prefix$digits';
  }

  static const _space = '\u00a0';

  /// Some languages separate the time with a narrow space that the bundled font does not have.
  static String _spaced(String text) => text.replaceAll('\u202f', _space);
}
