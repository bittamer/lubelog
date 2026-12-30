import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/generated/odometrix_api.dart' hide Reading, VehicleDistance;
import '../../../core/l10n/formats.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/attachment_api.dart';
import '../../../core/sync/record_api.dart';
import '../../../core/sync/sync_engine.dart';
import '../../garage/data/garage_repository.dart';
import '../../vehicles/domain/vehicles.dart';
import 'vehicle_distance.dart';

/// Every record of the signed-in account's garage on this device, newest first. Those still waiting
/// for the server are among them. Whatever this version cannot read is left out. The month then counts
/// as partial, or the record waits in [unreadableProvider].
final timelineProvider = StreamProvider.autoDispose<List<LocalRecord>>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  final garage = ref.watch(personalGarageProvider(account).select((garage) => garage.value?.id));
  if (garage == null) return const Stream.empty();
  return ref
      .watch(localStoreProvider(account))
      .watchRecords(garage)
      .map(
        (records) => [
          for (final record in records)
            if (record.readable) record,
        ],
      );
});

/// Records another version of the app left here unsent, which this one cannot read.
final unreadableProvider = StreamProvider.autoDispose<List<LocalRecord>>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  final garage = ref.watch(personalGarageProvider(account).select((garage) => garage.value?.id));
  if (garage == null) return const Stream.empty();
  return ref.watch(localStoreProvider(account)).watchUnreadable(garage);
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

/// What the server's timeline held when it was last asked. Null when this device never asked.
final historySummaryProvider = StreamProvider.autoDispose<HistorySummary?>((ref) {
  final account = ref.watch(accountIdProvider);
  return account == null ? const Stream.empty() : ref.watch(localStoreProvider(account)).watchSummary();
});

/// Records of one vehicle in one month, such as 2026-12, that the server has and this device lacks.
typedef HistoryGap = ({String vehicleId, String month, int records});

/// The month of [at] on this device's calendar, as the summary names it.
String monthKey(DateTime at) {
  final here = at.toLocal();
  return '${here.year}-${'${here.month}'.padLeft(2, '0')}';
}

/// Every month that is only partly here, the newest first. Archived vehicles cause them until
/// somebody asks for their history.
final historyGapsProvider = Provider.autoDispose<List<HistoryGap>>((ref) {
  final months = ref.watch(historySummaryProvider).value?.months;
  final records = ref.watch(timelineProvider).value;
  final vehicles = ref.watch(vehicleListProvider).value;
  if (months == null || records == null || vehicles == null) return const [];
  final here = <String, int>{}, hereByMonth = <(String, String), int>{}, there = <String, int>{};
  for (final record in records) {
    if (record.syncStatus != SyncStatus.synced) continue;
    here.update(record.vehicleId, (count) => count + 1, ifAbsent: () => 1);
    hereByMonth.update((record.vehicleId, monthKey(record.occurredAt)), (count) => count + 1, ifAbsent: () => 1);
  }
  for (final month in months) {
    there.update(month.vehicleId, (count) => count + month.records, ifAbsent: () => month.records);
  }
  final known = {for (final vehicle in vehicles) vehicle.id};
  return [
    for (final (:vehicleId, :month, :records) in [
      for (final month in months)
        (
          vehicleId: month.vehicleId,
          month: month.month,
          records: month.records - (hereByMonth[(month.vehicleId, month.month)] ?? 0),
        ),
    ])
      // A phone that crossed time zones may count a month differently. Its totals still agree.
      if (records > 0 && known.contains(vehicleId) && (here[vehicleId] ?? 0) < there[vehicleId]!)
        (vehicleId: vehicleId, month: month, records: records),
  ]..sort((a, b) => b.month.compareTo(a.month));
});

/// Archived vehicles may have records nobody has counted for this device yet.
final historyUncountedProvider = Provider.autoDispose<bool>((ref) {
  final summary = ref.watch(historySummaryProvider);
  return summary.hasValue && summary.value == null && ref.watch(archivedVehiclesProvider).isNotEmpty;
});

/// Whether what is here is all there is, for one vehicle or with null for the whole garage. Only then
/// does an empty timeline mean that nothing was logged.
final historyCompleteProvider = Provider.autoDispose.family<bool, String?>(
  (ref, vehicleId) =>
      ref.watch(timelineProvider).hasValue &&
      ref.watch(lastSyncedProvider).value != null &&
      !ref.watch(historyUncountedProvider) &&
      !ref.watch(historyGapsProvider).any((gap) => vehicleId == null || gap.vehicleId == vehicleId),
);

/// Brings in the history of one vehicle when somebody asks for it.
final historyLoaderProvider = NotifierProvider.autoDispose.family<HistoryLoader, HistoryLoading, String>(
  HistoryLoader.new,
);

typedef HistoryLoading = ({bool busy, bool failed});

class HistoryLoader extends Notifier<HistoryLoading> {
  HistoryLoader(this._vehicleId);
  final String _vehicleId;

  @override
  HistoryLoading build() => (busy: false, failed: false);

  Future<void> load() async {
    final account = ref.read(accountIdProvider);
    if (state.busy || account == null) return;
    state = (busy: true, failed: false);
    var failed = false;
    try {
      final garage = await ref.read(personalGarageProvider(account).future);
      if (!ref.mounted) return;
      await SyncEngine(
        ref.read(localStoreProvider(account)),
        ref.read(recordApiProvider),
        ref.read(attachmentStoreProvider(account)),
        ref.read(attachmentApiProvider),
      ).load(garage.id, _vehicleId);
    } on Object {
      failed = true;
    }
    if (ref.mounted) state = (busy: false, failed: failed);
  }
}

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
