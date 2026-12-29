import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/formats.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../garage/data/garage_repository.dart';
import '../../vehicles/domain/vehicles.dart';
import 'vehicle_distance.dart';

/// Every record of the signed-in account's garage on this device, newest first. Those still waiting
/// for the server are among them.
final timelineProvider = StreamProvider.autoDispose<List<LocalRecord>>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  final garage = ref.watch(personalGarageProvider(account).select((garage) => garage.value?.id));
  if (garage == null) return const Stream.empty();
  return ref.watch(localStoreProvider(account)).watchRecords(garage);
});

final lastSyncedProvider = StreamProvider.autoDispose<DateTime?>((ref) {
  final account = ref.watch(accountIdProvider);
  return account == null ? const Stream.empty() : ref.watch(localStoreProvider(account)).watchLastSynced();
});

/// The vehicle this account logged last on this device.
final lastLoggedProvider = StreamProvider.autoDispose<String?>((ref) {
  final account = ref.watch(accountIdProvider);
  return account == null ? const Stream.empty() : ref.watch(localStoreProvider(account)).watchLastVehicle();
});

/// How far a vehicle went, from every reading on this device.
final vehicleDistanceProvider = Provider.autoDispose.family<VehicleDistance, String>(
  (ref, vehicleId) => VehicleDistance.measure([
    for (final record in ref.watch(timelineProvider).value ?? const <LocalRecord>[])
      if (record.vehicleId == vehicleId) ?record.observation,
  ]),
);

/// What the vehicle's odometer shows now. Null without a reading.
final latestReadingProvider = Provider.autoDispose.family<LocalRecord?, String>((ref, vehicleId) {
  final latest = ref.watch(vehicleDistanceProvider(vehicleId)).latest?.reading.id;
  return ref.watch(timelineProvider).value?.where((record) => record.clientId == latest).firstOrNull;
});

/// Whether an empty timeline really means that nothing was logged.
final timelineCompleteProvider = Provider.autoDispose<bool>(
  (ref) => ref.watch(timelineProvider).hasValue && ref.watch(lastSyncedProvider).value != null,
);

extension Reading on LocalRecord {
  /// The reading in this person's unit.
  Decimal? odometer(Formats formats) => switch ((enteredValue, enteredUnit, odometerKm)) {
    (final value?, final unit?, final km?) => formats.odometer(Decimal.parse(value), unit, Decimal.parse(km)),
    _ => null,
  };

  Observation? get observation => switch ((enteredValue, enteredUnit)) {
    (final value?, final unit?) => Observation(
      id: clientId,
      at: occurredAt,
      value: Decimal.parse(value),
      unit: unit,
      change: meterChange,
      end: meterEnd == null ? null : Decimal.parse(meterEnd!),
    ),
    _ => null,
  };
}
