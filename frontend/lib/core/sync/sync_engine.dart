import '../api/api_failure.dart';
import '../api/generated/odometrix_api.dart';
import '../storage/attachment_store.dart';
import '../storage/local_store.dart';
import 'attachment_api.dart';
import 'record_api.dart';

/// Moves records and their files between this device and the server, one pass at a time.
class SyncEngine {
  const SyncEngine(this._store, this._api, this._attachments, this._attachmentApi);
  final LocalStore _store;
  final RecordApi _api;
  final AttachmentStore _attachments;
  final AttachmentApi _attachmentApi;

  /// Answers about the record or file itself. Sending it again unchanged would get the same one. Any
  /// other failure, including one this version does not know, says nothing about it.
  static const refusals = {
    'invalid',
    'permission_denied',
    'not_found',
    'conflict',
    'vehicle_archived',
    'currency_mismatch',
    'unsupported_file',
    ApiFailure.fileTooLarge,
  };

  /// This device no longer has the bytes it should send.
  static const fileMissing = 'file_missing';

  /// Send what waits here, records before the files that belong to them. A refused one does not
  /// hold up the others. Throws at the first failure that would meet every one, and leaves the
  /// rest waiting.
  Future<void> push({bool refusedToo = false}) async {
    for (final record in await _store.waiting(refused: refusedToo)) {
      final sending = await _store.beginAttempt(record);
      if (sending == null) continue;
      try {
        await _store.accept(await _api.sendRecord(sending));
      } on ApiFailure catch (failure, trace) {
        final refused = refusals.contains(failure.code);
        await _store.endAttempt(sending, failure.code, refused: refused);
        if (!refused) Error.throwWithStackTrace(failure, trace);
      }
    }
    await _pushFiles(refusedToo: refusedToo);
  }

  Future<void> _pushFiles({required bool refusedToo}) async {
    ApiFailure? later;
    for (final attachment in await _attachments.waiting(refused: refusedToo)) {
      final sending = await _attachments.beginAttempt(attachment);
      if (sending == null) continue;
      final bytes = await _attachments.read(sending);
      if (bytes == null) {
        await _attachments.endAttempt(sending, fileMissing, refused: true);
        continue;
      }
      try {
        await _attachments.accept(sending.garageId, await _attachmentApi.send(sending, bytes));
      } on ApiFailure catch (failure, trace) {
        if (failure.code == ApiFailure.attachmentRemoved) {
          await _attachments.drop(sending);
          continue;
        }
        final refused = refusals.contains(failure.code);
        await _attachments.endAttempt(sending, failure.code, refused: refused);
        if (refused) continue;
        // One file can be too much for the server while the others are not.
        if (failure.code != ApiFailure.serverError) Error.throwWithStackTrace(failure, trace);
        later = failure;
      }
    }
    if (later != null) throw later;
  }

  /// Bring in what other devices saved for active vehicles, plus attachment metadata. Archived
  /// vehicles' records wait for [load]; attachment bytes come when they are opened.
  Future<void> pull(String garageId) async {
    late AttachmentList attachments;
    await Future.wait([
      _fetch(garageId, () => _api.active(garageId)),
      _attachmentApi.all(garageId).then((found) => attachments = found),
    ]);
    await _attachments.merge(garageId, attachments);
  }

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
