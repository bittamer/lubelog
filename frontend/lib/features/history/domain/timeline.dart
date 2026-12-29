import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/formats.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../garage/data/garage_repository.dart';
import '../../vehicles/domain/vehicles.dart';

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

/// What the vehicle's odometer showed most recently. Null without a reading.
final latestReadingProvider = Provider.autoDispose.family<LocalRecord?, String>(
  (ref, vehicleId) => ref
      .watch(timelineProvider)
      .value
      ?.where((record) => record.vehicleId == vehicleId && record.odometerKm != null)
      .firstOrNull,
);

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
}
