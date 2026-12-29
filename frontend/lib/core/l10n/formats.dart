import 'package:decimal/decimal.dart';
import 'package:decimal/intl.dart';
import 'package:intl/intl.dart';
import 'package:rational/rational.dart';

import 'units.dart';

/// Writes amounts and measurements for one language and one person's units.
///
/// Quantities arrive in kilometres, litres and kilowatt-hours. Values stay exact until the last
/// step, then round half away from zero. Rates return null when there is nothing to divide by, so
/// a gap in the records never reads as zero.
class Formats {
  const Formats(this.language, this.units);
  final String language;
  final Units units;

  static final _kmPerMile = Rational.parse('1.609344');
  static final _litresPerGallon = Rational.parse('3.785411784');

  String get distanceUnit => units.distance.name;
  String get volumeUnit => units.volume == VolumeUnit.litre ? 'L' : 'gal';

  String money(Decimal amount, String currency) => _money(amount.toRational(), currency);

  String distance(Decimal km, {int places = 0}) =>
      _measure(_distance(km), distanceUnit, minPlaces: places, places: places);

  String volume(Decimal litres) => _measure(_volume(litres), volumeUnit, places: 2);

  String energy(Decimal kwh) => _measure(kwh.toRational(), 'kWh', places: 2);

  String? costPerDistance(Decimal cost, String currency, Decimal km) {
    final rate = _rate(cost.toRational(), _distance(km));
    return rate == null ? null : '${_money(rate, currency)}/$distanceUnit';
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

  String _money(Rational amount, String currency) {
    final known = NumberFormat.simpleCurrency(locale: 'en', name: currency);
    final places = known.decimalDigits ?? 2;
    final symbol = known.currencySymbol;
    // A word such as Rp needs a gap. A sign such as $ does not.
    final gap = symbol.contains(RegExp(r'[A-Za-z]$')) ? _space : '';
    return _number(amount, minPlaces: places, places: places, prefix: '$symbol$gap');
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
}
