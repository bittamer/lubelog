import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:web/web.dart' as web;

import 'database.dart';
import 'file_store.dart';

class ReceiptDraft {
  ReceiptDraft(this.id, this.name, this.mimeType, this.bytes);
  final String id;
  final String name;
  final String mimeType;
  final Uint8List bytes;
}

class Draft {
  Draft({required this.id, required this.odometerKm, this.note, this.receipt});

  /// Created with the form and kept across failed saves and retries.
  final String id;
  final int odometerKm;
  final String? note;
  final ReceiptDraft? receipt;
}

class CaptureRepository {
  CaptureRepository({
    required this.policy,
    this.interruptMigration = false,
    this.reopenAfterFailure = true,
  });

  final StoragePolicy policy;
  final bool interruptMigration;

  /// Test hook: `false` demonstrates what happens without the reopen below.
  final bool reopenAfterFailure;
  late FileStore files;
  late AppDatabase db;
  late String backend;
  bool _isOpen = false;

  Future<void> open() async {
    final (connection, storage) = await openStorage(policy);
    backend = storage.name;
    // Orphan cleanup must only see files belonging to the database we opened.
    files = FileStore(storage.storageApi?.name ?? 'memory');
    db = AppDatabase(connection, interruptMigration: interruptMigration);
    try {
      // Drift opens lazily. Force the migration to finish or fail here.
      await db.customSelect('SELECT 1').get();
    } catch (_) {
      // Otherwise Drift's worker keeps serving the failed instance and every
      // later attempt fails too.
      await db.close();
      rethrow;
    }
    _isOpen = true;
  }

  Future<void> _reopen() async {
    if (_isOpen) {
      _isOpen = false;
      await db.close();
    }
    await open();
  }

  /// Returns only after storage committed the receipt bytes and the entry.
  Future<void> save(Draft draft) => withLock(_captureLock, () => _save(draft));

  static const _captureLock = 'odometrix-capture';

  Future<void> _save(Draft draft) async {
    final receipt = draft.receipt;
    // Reopening after an earlier failure can itself fail on full storage.
    if (!_isOpen) await open();
    try {
      String? digest;
      if (receipt != null) {
        digest = sha256.convert(receipt.bytes).toString();
        // Bytes first, so a committed row never refers to a missing file. A
        // crash in between leaves an orphan that [sweepOrphans] removes.
        await files.write(receipt.id, receipt.bytes, digest);
      }
      await db.transaction(() async {
        await db
            .into(db.entries)
            .insert(
              EntriesCompanion.insert(
                id: draft.id,
                vehicle: 'Avanza',
                recordedAt: DateTime.now().millisecondsSinceEpoch,
                odometerKm: draft.odometerKm,
                note: Value(draft.note),
              ),
            );
        if (receipt != null) {
          await db
              .into(db.attachments)
              .insert(
                AttachmentsCompanion.insert(
                  id: receipt.id,
                  entryId: draft.id,
                  fileName: receipt.name,
                  mimeType: receipt.mimeType,
                  byteLength: receipt.bytes.length,
                  sha256: digest!,
                ),
              );
        }
      });
    } catch (_) {
      if (reopenAfterFailure) {
        // With IndexedDB the row can survive in the worker's memory although its
        // flush failed. Reload what storage really holds before anything else.
        try {
          await _reopen();
        } catch (_) {
          // Nothing can be read back. An orphaned file is swept at next start.
        }
        if (!_isOpen) rethrow;
      }
      final saved = await (db.select(
        db.entries,
      )..where((e) => e.id.equals(draft.id))).getSingleOrNull();
      final storedFiles = [
        for (final file in await attachmentsFor(draft.id)) file.id,
      ];
      // The commit may have reached storage with only the acknowledgement lost.
      // A draft edited since then must not be confirmed by the earlier version.
      if (reopenAfterFailure &&
          saved != null &&
          saved.odometerKm == draft.odometerKm &&
          saved.note == draft.note &&
          storedFiles.singleOrNull == receipt?.id) {
        return;
      }
      if (receipt != null && !storedFiles.contains(receipt.id)) {
        await files.delete(receipt.id);
      }
      rethrow;
    }
  }

  Future<List<Entry>> history({String search = '', int limit = 20}) {
    final query = db.select(db.entries)
      ..where((e) => e.vehicle.equals('Avanza'))
      ..orderBy([
        (e) => OrderingTerm.desc(e.recordedAt),
        (e) => OrderingTerm.asc(e.id),
      ])
      ..limit(limit);
    if (search.isNotEmpty) query.where((e) => e.note.contains(search));
    return query.get();
  }

  Future<List<Entry>> pending() =>
      (db.select(db.entries)
            ..where((e) => e.state.equals('pending'))
            ..orderBy([(e) => OrderingTerm.asc(e.recordedAt)]))
          .get();

  Future<List<Attachment>> attachmentsFor(String entryId) => (db.select(
    db.attachments,
  )..where((a) => a.entryId.equals(entryId))).get();

  /// Removes files left by a crash between the file write and the row commit.
  ///
  /// Holds the capture lock so a save in another tab cannot lose its file.
  Future<int> sweepOrphans() => withLock(_captureLock, () async {
    final known = (await db.select(db.attachments).get()).map((a) => a.id);
    final orphans = (await files.list()).toSet().difference(known.toSet());
    for (final id in orphans) {
      await files.delete(id);
    }
    return orphans.length;
  });
}

/// Serializes [body] across every tab of this origin.
Future<T> withLock<T>(String name, Future<T> Function() body) async {
  final result = Completer<T>();
  // The error can arrive before the caller awaits it below.
  result.future.ignore();
  await web.window.navigator.locks
      .request(
        name,
        ((web.Lock? _) => body()
                .then(result.complete, onError: result.completeError)
                .toJS)
            .toJS,
      )
      .toDart;
  return result.future;
}

class SyncService {
  SyncService(this.repository);
  final CaptureRepository repository;

  Future<({int accepted, String? error})> run() =>
      withLock('odometrix-sync', () async {
        var accepted = 0;
        for (final entry in await repository.pending()) {
          try {
            await _submit(entry);
            accepted++;
          } catch (error) {
            // Transport failure and lost response look identical here. Keep the
            // entry and its id, and let the server recognize a repeat.
            await (repository.db.update(
              repository.db.entries,
            )..where((e) => e.id.equals(entry.id))).write(
              EntriesCompanion(
                attempts: Value(entry.attempts + 1),
                lastError: Value('$error'),
              ),
            );
            return (accepted: accepted, error: '$error');
          }
        }
        return (accepted: accepted, error: null);
      });

  Future<void> _submit(Entry entry) async {
    final db = repository.db;
    final attachments = await repository.attachmentsFor(entry.id);
    for (final file in attachments.where((a) => !a.uploaded)) {
      final bytes = await repository.files.read(file.id);
      if (bytes == null) throw StateError('Receipt ${file.id} is missing');
      await _send(file.id, 'PUT', 'api/files/${file.id}', bytes.toJS, {
        'content-type': file.mimeType,
        'x-content-sha256': file.sha256,
      });
      await (db.update(db.attachments)..where((a) => a.id.equals(file.id)))
          .write(const AttachmentsCompanion(uploaded: Value(true)));
    }
    await _send(
      entry.id,
      'POST',
      'api/records',
      jsonEncode({
        'id': entry.id,
        'vehicle': entry.vehicle,
        'recorded_at': entry.recordedAt,
        'odometer_km': entry.odometerKm,
        'note': entry.note,
        'files': [for (final a in attachments) a.id],
      }).toJS,
      {'content-type': 'application/json'},
    );
    await (db.update(db.entries)..where((e) => e.id.equals(entry.id))).write(
      const EntriesCompanion(state: Value('accepted'), lastError: Value(null)),
    );
  }

  Future<void> _send(
    String id,
    String method,
    String path,
    JSAny payload,
    Map<String, String> headers,
  ) async {
    final response = await web.window
        .fetch(
          path.toJS,
          web.RequestInit(
            method: method,
            body: payload,
            headers: headers.jsify()! as JSObject,
            signal: web.AbortSignal.timeout(15000),
          ),
        )
        .toDart;
    if (!response.ok) throw StateError('Server answered ${response.status}');
    // Only a complete answer naming this submission counts as accepted.
    final body = jsonDecode((await response.text().toDart).toDart);
    if (body is! Map || body['id'] != id) {
      throw StateError('Unexpected acknowledgement');
    }
  }
}
