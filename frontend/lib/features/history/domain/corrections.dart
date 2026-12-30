import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/l10n/units.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/record_api.dart';
import '../../garage/data/garage_repository.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicles.dart';
import 'timeline.dart';
import 'vehicle_distance.dart';

final storedCorrectionsProvider = StreamProvider.autoDispose<Map<String, LocalRecord>>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  final garage = ref.watch(personalGarageProvider(account)).value;
  if (garage == null) return const Stream.empty();
  return ref.watch(localStoreProvider(account)).watchCorrections(garage.id);
});

/// Those this version can open. The others wait in Needs attention.
final correctionsProvider = Provider.autoDispose<AsyncValue<Map<String, LocalRecord>>>(
  (ref) => ref
      .watch(storedCorrectionsProvider)
      .whenData(
        (all) => {
          for (final MapEntry(:key, :value) in all.entries)
            if (value.readable) key: value,
        },
      ),
);

String editNumber(Formats formats, String? value) => value == null ? '' : formats.write(Decimal.parse(value));

String changeProblem(Object error, Strings s) => switch (error) {
  ApiFailure(code: 'stale_record') => s.recordStale,
  ApiFailure(code: ApiFailure.notFound) => s.recordGone,
  ApiFailure(code: ApiFailure.permissionDenied || 'vehicle_archived') => s.recordRefused,
  ApiFailure(code: 'invalid' || 'currency_mismatch') => s.recordInvalid,
  ApiFailure() => s.recordOnline,
  _ => s.notSavedHere,
};

/// Pin the version that was reviewed, even when sync refreshes History behind the form.
class RecordEdit {
  const RecordEdit(this.original, this.draft);
  final LocalRecord original;
  final LocalRecord? draft;
  LocalRecord get initial => draft ?? original;

  Formats formats(Formats preferences) => Formats(
    preferences.language,
    Units(
      distance: initial.enteredUnit ?? preferences.units.distance,
      volume: initial.fuel == null ? preferences.units.volume : VolumeUnit.values.byName(initial.fuel!.unit.value),
    ),
  );

  Future<String> save(WidgetRef ref, NewRecord entry) async {
    final edit = entry.correct(original);
    final account = ref.read(accountIdProvider)!;
    final store = ref.read(localStoreProvider(account));
    final sync = ref.read(syncProvider(account).notifier);
    try {
      if (original.syncStatus == SyncStatus.synced) {
        final answer = await ref.read(recordApiProvider).replace(edit);
        await store.accept(answer, correction: true);
        if (draft != null) await store.forgetCorrection(original);
        return original.clientId;
      } else if (original.syncStatus == SyncStatus.failed) {
        final nextId = await ref.read(attachmentStoreProvider(account)).resolveRefusedRecord(original, edit);
        if (nextId == null) throw const ApiFailure('stale_record');
        return nextId;
      } else if (!await store.correctUnsent(original, edit)) {
        throw const ApiFailure('stale_record');
      }
      if (draft != null) await store.forgetCorrection(original);
      return original.clientId;
    } on ApiFailure catch (error, trace) {
      if (error.code == 'stale_record' || error.code == ApiFailure.notFound) {
        await store.preserveCorrection(edit);
      }
      Error.throwWithStackTrace(error, trace);
    } finally {
      unawaited(sync.sync(pull: false));
    }
  }
}

VehicleDistance distanceForEdit(WidgetRef ref, String vehicle, RecordEdit? edit) => edit == null
    ? ref.read(vehicleDistanceProvider(vehicle))
    : VehicleDistance.measure([
        for (final row in ref.read(timelineProvider).value ?? const <LocalRecord>[])
          if (row.vehicleId == vehicle && row.clientId != edit.original.clientId) ?row.observation,
      ]);
