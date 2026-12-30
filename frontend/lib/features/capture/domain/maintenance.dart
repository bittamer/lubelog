import 'dart:convert';

import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../vehicles/domain/vehicles.dart';

extension Visit on LocalRecord {
  Maintenance? get visit =>
      maintenanceJson == null ? null : Maintenance.fromJson(jsonDecode(maintenanceJson!) as Map<String, Object?>);

  String visitPrice(Strings strings, Formats formats) {
    if (totalAmount == null) return strings.visitUnknown;
    final amount = Decimal.parse(totalAmount!);
    return amount == Decimal.zero ? strings.visitFree : visitMoney(amount, currency, formats);
  }
}

// Keep fractional units visible even when the currency normally has none.
String visitMoney(Decimal amount, String currency, Formats formats) =>
    amount.scale == 0 ? formats.money(amount, currency) : '${formats.write(amount)} $currency';

String visitKind(VisitCategory category, Strings strings) => switch (category) {
  VisitCategory.service => strings.visitService,
  VisitCategory.repair => strings.visitRepair,
  VisitCategory.upgrade => strings.visitUpgrade,
};

/// Everything a visit says was done, its description first.
Iterable<String> visitTasks(LocalRecord record) {
  final seen = <String>{};
  return [
    record.description,
    ...?record.visit?.items?.map((item) => item.description),
  ].where((task) => task.trim().isNotEmpty && seen.add(task.trim().toLowerCase()));
}

/// The last visit on this vehicle that did [task], whatever the case it was typed in. History
/// arrives newest first. One the server refused may never have happened.
LocalRecord? lastVisitFor(String task, String vehicleId, Iterable<LocalRecord> records) {
  final wanted = task.trim().toLowerCase();
  if (wanted.isEmpty) return null;
  return records
      .where(
        (record) =>
            record.vehicleId == vehicleId &&
            record.maintenanceJson != null &&
            record.syncStatus != SyncStatus.failed &&
            visitTasks(record).any((done) => done.trim().toLowerCase() == wanted),
      )
      .firstOrNull;
}

/// History arrives newest first. Reuse only work on this vehicle.
Iterable<String> visitSuggestions(Vehicle vehicle, Iterable<LocalRecord> records, Strings strings) sync* {
  final seen = <String>{};
  for (final record in records) {
    if (record.vehicleId != vehicle.id) continue;
    final detail = record.visit;
    if (detail == null) continue;
    for (final task in [...?detail.items?.map((item) => item.description), record.description]) {
      if (seen.add(task.toLowerCase())) yield task;
      if (seen.length == 3) break;
    }
    if (seen.length == 3) break;
  }
  for (final task in [
    vehicle.powertrain.takesFuel ? strings.visitOil : strings.visitBattery,
    if (vehicle.vehicleClass == VehicleClass.motorcycle && vehicle.powertrain.takesFuel) strings.visitChain,
    if (vehicle.vehicleClass == VehicleClass.car) strings.visitRotate,
    strings.visitTires,
    strings.visitBrakes,
  ]) {
    if (seen.add(task.toLowerCase())) yield task;
  }
}
