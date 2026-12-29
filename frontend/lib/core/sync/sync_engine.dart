import '../api/api_failure.dart';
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

  /// Bring in what other devices saved.
  Future<void> pull(String garageId) async => _store.merge(garageId, await _api.all(garageId));
}
