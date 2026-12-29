import 'package:decimal/decimal.dart';

enum DistanceUnit {
  km,
  mi;

  static final kmPerMile = Decimal.parse('1.609344');

  /// Exact kilometres, not rounded.
  Decimal toKm(Decimal distance) => this == km ? distance : distance * kmPerMile;
}

/// US gallons. Fuel is stored with the unit it was bought in, so this only affects display.
enum VolumeUnit { litre, gallon }

/// How one person likes to read distance and fuel. Charging is always in kWh.
class Units {
  const Units({this.distance = DistanceUnit.km, this.volume = VolumeUnit.litre});
  final DistanceUnit distance;
  final VolumeUnit volume;

  @override
  bool operator ==(Object other) => other is Units && other.distance == distance && other.volume == volume;

  @override
  int get hashCode => Object.hash(distance, volume);
}
