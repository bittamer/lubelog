import '../api/api_failure.dart';
import '../api/generated/odometrix_api.dart';
import '../storage/attachment_store.dart';
import '../storage/local_database.dart';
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

  /// Only a capture which beat the first send can be undone offline. Otherwise
  /// recover the server ID with the same idempotent submission, never a new ID.
  Future<void> undo(NewRecord entry, String id, Set<String> files) async {
    var record = await _attachments.beginUndo(entry, id, files);
    if (record == null) return;
    if (record.syncStatus != SyncStatus.synced) {
      await _store.accept(await _api.sendRecord(record));
      record = await _attachments.beginUndo(entry, id, files);
      if (record == null || record.syncStatus != SyncStatus.synced) throw const RecordChanged();
    }
    for (var attempt = 0; ; attempt++) {
      try {
        await _api.remove(record);
        break;
      } on ApiFailure catch (failure) {
        // One identical retry can confirm a lost 204. Either attempt can be refused.
        if (attempt == 0 && failure.code == ApiFailure.unreachable) continue;
        if (refusals.contains(failure.code) || failure.code == 'stale_record') {
          await _attachments.refuseUndo(record);
        }
        rethrow;
      }
    }
    if (!await _attachments.dropRecord(record, undoFiles: files)) throw const RecordChanged();
  }

  /// Send what waits here, records before the files that belong to them. A refused one does not
  /// hold up the others. Throws at the first failure that would meet every one, and leaves the
  /// rest waiting.
  Future<void> push({bool refusedToo = false}) async {
    for (final record in await _store.waiting(refused: refusedToo)) {
      if (!record.readable) {
        // Left exactly as it is, for the owner to export or for an app that knows it.
        if (record.lastError != LocalStore.incompatible) {
          await _store.endAttempt(record, LocalStore.incompatible, refused: true);
        }
        continue;
      }
      final sending = await _store.beginAttempt(record);
      if (sending == null) continue;
      try {
        await _store.accept(await _api.sendRecord(sending));
      } on ApiFailure catch (failure, trace) {
        final refused = refusals.contains(failure.code);
        await _store.endAttempt(sending, failure.code, refused: refused, fields: failure.fields);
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
  Future<void> pull(
    String garageId, {
    Future<void> Function()? refreshVehicles,
    Future<void> Function()? refreshReminders,
  }) async {
    var previous = await _store.cursor(garageId);
    var restarted = false;
    while (true) {
      final pages = <ChangePage>[];
      Set<String>? replaceable;
      try {
        pages.add(await _api.changes(garageId, previous));
      } on ApiFailure catch (failure) {
        if (previous == null || restarted || failure.code != 'cursor_expired') rethrow;
        restarted = true;
        // No network waits inside SQLite. A failed rebuild leaves the expired cursor for retry.
        replaceable = await _store.syncedIds(garageId);
        final seen = <String>{previous};
        String? next;
        do {
          final page = await _api.changes(garageId, next);
          if (!seen.add(page.cursor)) throw const ApiFailure(ApiFailure.unreachable);
          pages.add(page);
          next = page.cursor;
          replaceable.removeAll(page.records.map((record) => record.clientId));
        } while (pages.last.more);
      }
      // Starting over may lead to another branch of the database, whose journal says nothing of what
      // it lacks. Only asking again removes that here.
      final all = replaceable != null;
      if (all || pages.any((page) => page.vehiclesChanged)) await refreshVehicles?.call();
      if (all || pages.any((page) => page.remindersChanged)) await refreshReminders?.call();
      final page = pages.last;
      final summary = !page.more && page.cursor != previous ? await _api.summary(garageId) : null;
      if (!await _attachments.applyPages(pages, previous, summary, obsolete: replaceable)) {
        // Another tab moved ahead while the page was in flight.
        previous = await _store.cursor(garageId);
        if (previous == null) return;
        continue;
      }
      if (!page.more) return;
      previous = page.cursor;
    }
  }

  /// Bring in the whole history of one vehicle.
  Future<void> load(String garageId, String vehicleId) async {
    while (true) {
      final previous = await _store.cursor(garageId);
      final summary = await _api.summary(garageId);
      final records = await _api.ofVehicle(garageId, vehicleId);
      if (await _store.mergeHistory(garageId, previous, records, summary)) return;
    }
  }
}
