import 'dart:convert';

import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';

/// Round once at the precision of Record.total_amount.
Decimal chargingCost(Decimal energy, Decimal tariff) => (energy * tariff).round(scale: 3);

extension SessionRecord on LocalRecord {
  Charging? get session =>
      chargingJson == null ? null : Charging.fromJson(jsonDecode(chargingJson!) as Map<String, Object?>);

  String sessionSummary(Strings strings, Formats formats, {bool detailed = false}) {
    final detail = session!;
    return [
      detail.location.label(strings),
      if (detail.energyKwh case final kwh?) '${formats.write(Decimal.parse(kwh))} kWh',
      if (totalAmount case final amount?) '${formats.write(Decimal.parse(amount))} $currency',
      if (detailed) ...[
        if (detail.tariffPerKwh case final tariff?) '${formats.write(Decimal.parse(tariff))} $currency/kWh',
        if (detail.powerKw case final power?) '${formats.write(Decimal.parse(power))} kW',
        if (detail.current case final current?) current.value.toUpperCase(),
        if (detail.durationMinutes case final minutes?) '${strings.chargeMinutes} $minutes',
        if (detail.batteryStart case final start?) '${strings.chargeStart} $start',
        if (detail.batteryEnd case final end?) '${strings.chargeEnd} $end',
      ],
    ].join(' · ');
  }
}

extension LocationLabel on LocationEnum {
  String label(Strings strings) => switch (this) {
    LocationEnum.home => strings.chargeHome,
    LocationEnum.public => strings.chargePublic,
    LocationEnum.workplace => strings.chargeWork,
    LocationEnum.other => strings.chargeOther,
  };
}
