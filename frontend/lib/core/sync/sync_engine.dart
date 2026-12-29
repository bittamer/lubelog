import '../api/api_failure.dart';
import '../api/generated/odometrix_api.dart';
import '../storage/local_store.dart';
import 'record_api.dart';

/// Moves records between this device and the server, one pass at a time.
class SyncEngine {
  const SyncEngine(this._store, this._api);
  final LocalStore _store;
  final RecordApi _api;

  /// Answers about the record itself. Sending it again unchanged would get the same one. Any other
  /// failure, including one this version does not know, says nothing about the record.
  static const refusals = {'invalid', 'permission_denied', 'not_found', 'conflict', 'vehicle_archived'};

  /// Send what waits here. A refused record does not hold up the others. Throws at the first
  /// failure that would meet every record, and leaves the rest waiting.
  Future<void> push({bool refusedToo = false}) async {
    for (final record in await _store.waiting(refused: refusedToo)) {
      final sending = await _store.beginAttempt(record);
      if (sending == null) continue;
      try {
        await _store.accept(await _api.sendReading(sending));
      } on ApiFailure catch (failure, trace) {
        final refused = refusals.contains(failure.code);
        await _store.endAttempt(sending, failure.code, refused: refused);
        if (!refused) Error.throwWithStackTrace(failure, trace);
      }
    }
  }

  /// Bring in what other devices saved for active vehicles. Archived ones wait for [load].
  Future<void> pull(String garageId) => _fetch(garageId, () => _api.active(garageId));

  /// Bring in the whole history of one vehicle.
  Future<void> load(String garageId, String vehicleId) => _fetch(garageId, () => _api.ofVehicle(garageId, vehicleId));

  Future<void> _fetch(String garageId, Future<List<TimelineRecord>> Function() records) async {
    // Counted first. A record saved in between then makes this device hold more than the count, never
    // less, so nothing looks missing that is not.
    final summary = await _api.summary(garageId);
    await _store.merge(garageId, await records());
    await _store.keepSummary(summary);
  }
}
