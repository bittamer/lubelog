import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import 'vehicles.dart';

/// What the owner can type, by its name in the API.
enum VehicleField {
  name('name'),
  make('make'),
  model('model'),
  year('year'),
  licensePlate('license_plate'),
  vin('vin'),
  fuelTank('fuel_tank_litres'),
  battery('battery_capacity_kwh'),
  notes('notes'),
  purchasedAt('purchased_at'),
  purchasePrice('purchase_price'),
  purchaseOdometer('purchase_odometer_km'),
  soldAt('sold_at'),
  salePrice('sale_price'),
  saleOdometer('sale_odometer_km');

  const VehicleField(this.key);
  final String key;
}

typedef Problem = String Function(Strings strings);

/// An unsaved vehicle form. It outlives the screen, so Back never costs an entry.
class VehicleDraft {
  VehicleDraft(this._formats, {this.base})
    : vehicleClass = base?.vehicleClass,
      powertrain = base?.powertrain,
      text = {
        for (final field in VehicleField.values) field: TextEditingController(text: _show(_formats, field, base)),
      };

  static const classKey = 'vehicle_class', powertrainKey = 'powertrain';

  final Formats _formats;

  /// The vehicle being edited. A new one arrives here once the server has it, so that trying again
  /// after a later step fails edits it instead of adding another.
  Vehicle? base;

  /// Lets the server recognize a repeated request.
  final String submissionId = const Uuid().v4();

  VehicleClass? vehicleClass;
  Powertrain? powertrain;
  final Map<VehicleField, TextEditingController> text;

  /// A photo waiting to be uploaded, or a wish to remove the current one.
  Uint8List? photo;
  bool photoRemoved = false;

  bool get showsFuelTank => powertrain?.takesFuel ?? true;
  bool get showsBattery => powertrain != Powertrain.combustion;

  bool get isChanged =>
      photo != null ||
      photoRemoved ||
      vehicleClass != base?.vehicleClass ||
      powertrain != base?.powertrain ||
      text.entries.any((entry) => entry.value.text != _show(_formats, entry.key, base));

  /// What to correct before saving, by the field's name in the API.
  Map<String, Problem> problems() {
    final problems = <String, Problem>{
      if (vehicleClass == null) classKey: (strings) => strings.classMissing,
      if (powertrain == null) powertrainKey: (strings) => strings.powertrainMissing,
    };
    for (final field in VehicleField.values) {
      if (_isHidden(field)) continue;
      try {
        _value(field, text[field]!.text);
      } on _Unusable catch (error) {
        problems[field.key] = error.problem;
      }
    }
    final bought = text[VehicleField.purchasedAt]!.text, sold = text[VehicleField.soldAt]!.text;
    if (bought.isNotEmpty && sold.isNotEmpty && sold.compareTo(bought) < 0) {
      problems[VehicleField.soldAt.key] = (strings) => strings.saleBeforePurchase;
    }
    return problems;
  }

  /// What differs from [base], as the API wants it. For a new vehicle, everything that is filled in.
  /// Call this only without [problems].
  Map<String, Object?> changes() {
    final base = this.base;
    final changes = <String, Object?>{
      if (vehicleClass != base?.vehicleClass) classKey: vehicleClass!.value,
      if (powertrain != base?.powertrain) powertrainKey: powertrain!.value,
    };
    for (final field in VehicleField.values) {
      // A capacity that no longer applies leaves with the powertrain it belonged to.
      final hidden = _isHidden(field);
      if (hidden && powertrain == base?.powertrain) continue;
      final before = _value(field, _show(_formats, field, base), required: false);
      final after = hidden ? null : _value(field, text[field]!.text);
      if (after != before) changes[field.key] = after;
    }
    return changes;
  }

  bool _isHidden(VehicleField field) => switch (field) {
    VehicleField.fuelTank => !showsFuelTank,
    VehicleField.battery => !showsBattery,
    _ => false,
  };

  Object? _value(VehicleField field, String typed, {bool required = true}) {
    final value = typed.trim();
    final unusable = _Unusable((strings) => strings.numberInvalid(_formats.write(Decimal.parse('12.5'))));
    Decimal number() => _formats.read(value) ?? (throw unusable);
    int whole(int Function(Decimal) convert) {
      final result = convert(number());
      // The largest reading the server keeps.
      return result <= 2147483647 ? result : throw unusable;
    }

    String limited(Decimal amount, {required int digits, required int places}) =>
        amount.scale <= places && amount.truncate().toString().length <= digits ? '$amount' : throw unusable;

    switch (field) {
      case VehicleField.name:
        return value.isEmpty && required ? throw _Unusable((strings) => strings.nameMissing) : value;
      case VehicleField.make ||
          VehicleField.model ||
          VehicleField.licensePlate ||
          VehicleField.vin ||
          VehicleField.notes:
        return value;
      case _ when value.isEmpty:
        return null;
      case VehicleField.purchasedAt || VehicleField.soldAt:
        return value;
      case VehicleField.year:
        final year = int.tryParse(value);
        return year != null && year >= 1885 && year <= 2100 ? year : throw _Unusable((strings) => strings.yearInvalid);
      case VehicleField.purchasePrice || VehicleField.salePrice:
        return limited(number(), digits: 14, places: 3);
      case VehicleField.fuelTank:
        return limited(_formats.toLitres(number()), digits: 5, places: 2);
      case VehicleField.battery:
        return limited(number(), digits: 5, places: 2);
      case VehicleField.purchaseOdometer || VehicleField.saleOdometer:
        return whole(_formats.toKm);
    }
  }

  static String _show(Formats formats, VehicleField field, Vehicle? vehicle) {
    if (vehicle == null) return '';
    String amount(String? value, [String Function(Decimal)? write]) =>
        value == null ? '' : (write ?? formats.write)(Decimal.parse(value));
    String distance(int? km) => km == null ? '' : formats.writeDistance(km);
    return switch (field) {
      VehicleField.name => vehicle.name,
      VehicleField.make => vehicle.make,
      VehicleField.model => vehicle.model,
      VehicleField.year => '${vehicle.year ?? ''}',
      VehicleField.licensePlate => vehicle.licensePlate,
      VehicleField.vin => vehicle.vin,
      VehicleField.fuelTank => amount(vehicle.fuelTankLitres, formats.writeVolume),
      VehicleField.battery => amount(vehicle.batteryCapacityKwh),
      VehicleField.notes => vehicle.notes,
      VehicleField.purchasedAt => vehicle.purchasedAt ?? '',
      VehicleField.purchasePrice => amount(vehicle.purchasePrice),
      VehicleField.purchaseOdometer => distance(vehicle.purchaseOdometerKm),
      VehicleField.soldAt => vehicle.soldAt ?? '',
      VehicleField.salePrice => amount(vehicle.salePrice),
      VehicleField.saleOdometer => distance(vehicle.saleOdometerKm),
    };
  }
}

class _Unusable implements Exception {
  const _Unusable(this.problem);
  final Problem problem;
}

/// Unsaved forms, by account and vehicle. They survive a session that ended by itself, and leave
/// with an owner who signs out.
final vehicleDraftsProvider = Provider<Map<String, VehicleDraft>>((ref) {
  final drafts = <String, VehicleDraft>{};
  ref.listen(authControllerProvider, (_, auth) {
    if (auth is SignedOut && !auth.sessionEnded) drafts.clear();
  });
  return drafts;
});
