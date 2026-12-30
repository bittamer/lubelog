import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../api/generated/odometrix_api.dart';
import 'file_store.dart';
import 'local_database.dart';
import 'local_store.dart';

/// A photo or PDF the owner picked, before anything stored it.
class NewFile {
  NewFile({required this.name, required this.kind, required this.bytes});

  /// Kept across failed saves, so trying again can never add a second attachment.
  final String clientId = const Uuid().v4();
  final String name;
  final AttachmentKind kind;
  final Uint8List bytes;

  /// The largest file the server takes.
  static const largest = 15 * 1024 * 1024;

  /// What the bytes themselves say they are. Null when the server would refuse them.
  static AttachmentKind? kindOf(Uint8List bytes) {
    bool at(int offset, List<int> signature) =>
        bytes.length >= offset + signature.length &&
        signature.indexed.every((byte) => bytes[offset + byte.$1] == byte.$2);
    var start = at(0, const [0xef, 0xbb, 0xbf]) ? 3 : 0;
    while (start < bytes.length && start < 60 && const {9, 10, 11, 12, 13, 32}.contains(bytes[start])) {
      start++;
    }
    if (at(start, const [0x25, 0x50, 0x44, 0x46, 0x2d])) return AttachmentKind.pdf;
    final image =
        at(0, const [0xff, 0xd8, 0xff]) ||
        at(0, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) ||
        (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50]));
    return image ? AttachmentKind.image : null;
  }
}

final attachmentStoreProvider = Provider.autoDispose.family<AttachmentStore, String>(
  (ref, accountId) => AttachmentStore(
    ref.watch(localStoreProvider(accountId)),
    ref.watch(openFilesProvider)(accountId),
    budget: ref.watch(cacheBudgetProvider),
  ),
);

/// How many bytes of files the server also has may stay on this device.
final cacheBudgetProvider = Provider<int>((ref) => 100 * 1024 * 1024);

/// One account's attachments on this device. The database says what there is, and [FileStore] holds
/// the bytes. A file is written before the row that names it, and a row goes before its file, so
/// a crash in between leaves at most a file nobody names. [sweep] removes those.
///
/// A file the server does not have yet is never deleted to make room. Copies of the others go
/// first, the one opened longest ago before the rest.
class AttachmentStore {
  AttachmentStore(this._store, this._files, {required this.budget});
  final LocalStore _store;
  final FileStore _files;
  final int budget;

  /// Removed here. An answer that was on its way meanwhile must not bring them back.
  final _removed = <String>{};

  /// Everything in the garage, oldest first.
  Stream<List<LocalAttachment>> watch(String garageId) => _store.watch(
    (database) =>
        (database.select(database.localAttachments)
              ..where((row) => row.garageId.equals(garageId))
              ..orderBy([(row) => OrderingTerm.asc(row.createdAt), (row) => OrderingTerm.asc(row.clientId)]))
            .watch(),
  );

  Future<LocalAttachment?> find(String garageId, String clientId) =>
      _store.read((database) => _find(database, garageId, clientId));

  static Future<LocalAttachment?> _find(LocalDatabase database, String garageId, String clientId) => (database.select(
    database.localAttachments,
  )..where((row) => row.garageId.equals(garageId) & row.clientId.equals(clientId))).getSingleOrNull();

  Future<String> addReading(NewReading reading, List<NewFile> files) => addRecord(reading, files);

  /// Store an entry together with its files, all or nothing. See [LocalStore.addRecord].
  Future<String> addRecord(NewRecord entry, List<NewFile> files, {String? draftId}) => _withRoom(() async {
    final written = await _writeAll(files);
    final replaced = <String>[];
    try {
      return await _store.addRecord(
        entry,
        draftId: draftId,
        alongside: (database, record) async => replaced.addAll(await _attach(database, entry, record, written)),
        complete: (database, record) async {
          final rows = await _of(database, entry.garageId, record).get();
          final stored = {for (final row in rows) row.clientId};
          return stored.length == files.length && files.every((file) => stored.contains(file.clientId));
        },
      );
    } finally {
      await _forget([...written.values, ...replaced]);
    }
  });

  static SimpleSelectStatement<$LocalAttachmentsTable, LocalAttachment> _of(
    LocalDatabase database,
    String garageId,
    String record,
  ) =>
      database.select(database.localAttachments)
        ..where((row) => row.garageId.equals(garageId) & row.recordClientId.equals(record));

  /// Make [files] everything the record has. An earlier try may have stored others, although it
  /// seemed to fail. Returns the files that belong to nothing any more.
  static Future<List<String>> _attach(
    LocalDatabase database,
    NewRecord entry,
    String record,
    Map<NewFile, String> files,
  ) async {
    final wanted = {for (final file in files.keys) file.clientId};
    final dropped = [
      for (final row in await _of(database, entry.garageId, record).get())
        if (row.attempts == 0 && !wanted.contains(row.clientId)) row,
    ];
    for (final row in dropped) {
      await _delete(database, row);
    }
    final replaced = [for (final row in dropped) ?row.file];
    for (final MapEntry(key: file, value: name) in files.entries) {
      var clientId = file.clientId;
      final before = await _find(database, entry.garageId, clientId);
      if (before != null && before.attempts > 0) {
        if (before.recordClientId == record) continue;
        // It is on its way with the version of the entry that seemed to fail.
        clientId = const Uuid().v4();
      } else if (before?.file case final old?) {
        replaced.add(old);
      }
      await _insert(
        database,
        file,
        name,
        clientId: clientId,
        garageId: entry.garageId,
        vehicleId: entry.vehicleId,
        recordClientId: record,
      );
    }
    return replaced;
  }

  static Future<void> _insert(
    LocalDatabase database,
    NewFile file,
    String name, {
    required String clientId,
    required String garageId,
    required String vehicleId,
    required String? recordClientId,
  }) => database
      .into(database.localAttachments)
      .insertOnConflictUpdate(
        LocalAttachmentsCompanion.insert(
          garageId: garageId,
          clientId: clientId,
          vehicleId: vehicleId,
          recordClientId: Value(recordClientId),
          kind: file.kind.value,
          name: file.name,
          size: file.bytes.length,
          file: Value(name),
          fileSize: Value(file.bytes.length),
          usedAt: DateTime.now(),
          syncStatus: SyncStatus.pending,
          createdAt: DateTime.now(),
        ),
      );

  /// Store one file for a vehicle, or for a record that already exists. Returns only once it is in
  /// storage. Throws otherwise, and trying again with the same [NewFile] is safe.
  Future<void> add(NewFile file, {required String garageId, required String vehicleId, String? recordClientId}) =>
      _withRoom(() async {
        final written = await _writeAll([file]);
        try {
          await _store.write((database) async {
            // An earlier try got further than it seemed.
            if (await _find(database, garageId, file.clientId) != null) return;
            await _insert(
              database,
              file,
              written[file]!,
              clientId: file.clientId,
              garageId: garageId,
              vehicleId: vehicleId,
              recordClientId: recordClientId,
            );
          });
        } on Object catch (error, trace) {
          LocalAttachment? stored;
          try {
            stored = await find(garageId, file.clientId);
          } on Object {
            // Nothing can be read back, so nothing is confirmed.
          }
          if (stored == null) Error.throwWithStackTrace(error, trace);
        } finally {
          await _forget(written.values);
        }
      });

  Future<Map<NewFile, String>> _writeAll(List<NewFile> files) async {
    final written = <NewFile, String>{};
    try {
      for (final file in files) {
        written[file] = await _write(file.bytes);
      }
      return written;
    } on Object catch (error, trace) {
      await _forget(written.values);
      Error.throwWithStackTrace(error, trace);
    }
  }

  Future<String> _write(Uint8List bytes) async {
    final name = const Uuid().v4();
    await _files.write(name, bytes);
    return name;
  }

  /// Pending bytes must outlive the commit that deletes their references.
  Future<bool> clearCopies({PendingWork? discard}) async {
    final cleared = await _store.clearCopies(discard: discard, removeCopy: _files.delete);
    if (cleared && discard != null) {
      for (final row in discard.files) {
        if (row.file case final name?) await _files.delete(name);
      }
    }
    return cleared;
  }

  /// A portable snapshot. Never report a successful export with a missing original.
  Future<Uint8List> exportWork(PendingWork work) async {
    final files = <Map<String, Object?>>[];
    for (final row in work.files) {
      final bytes = await read(row);
      if (bytes == null || bytes.length != row.size) throw StateError('Missing attachment');
      files.add({...row.toJson()..remove('file'), 'base64': base64Encode(bytes)});
    }
    return utf8.encode(
      jsonEncode({
        'format': 'odometrix-pending-v1',
        'records': work.records,
        'files': files,
        'drafts': {for (final row in work.drafts) row.name: row.value},
      }),
    );
  }

  /// Try [save] again when copies the server also has could be cleared out of its way.
  Future<T> _withRoom<T>(Future<T> Function() save) async {
    final reclaim = [_clearCopies, _store.evictPhotos, _store.evictHistory].iterator;
    while (true) {
      try {
        return await save();
      } on StorageUnavailable {
        rethrow;
      } on Object catch (error, trace) {
        // A database write can fail as an I/O error when OPFS runs out of room.
        // Never erase history for a validation error or another programming failure.
        final pressure = RegExp(
          'QuotaExceededError|disk (I/O error|is full)|database or disk is full',
          caseSensitive: false,
        ).hasMatch(error.toString());
        while (true) {
          if (!pressure || !reclaim.moveNext()) {
            Error.throwWithStackTrace(error, trace);
          }
          if (await reclaim.current()) break;
        }
      }
    }
  }

  static Selectable<LocalAttachment> _copies(LocalDatabase database) => database.select(database.localAttachments)
    ..where((row) => row.syncStatus.equalsValue(SyncStatus.synced) & row.file.isNotNull())
    ..orderBy([(row) => OrderingTerm.desc(row.usedAt)]);

  /// Delete every copy the server also has. Returns whether there was any.
  Future<bool> _clearCopies() async {
    try {
      final copies = await _store.read((database) => _copies(database).get());
      // Files first here. Full storage may refuse the change to the database, and a row that names
      // a missing file only means asking the server again.
      for (final copy in copies) {
        await _files.delete(copy.file!);
      }
      if (copies.isEmpty) return false;
      try {
        await _detach(copies);
      } on Object {
        // [read] copes.
      }
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _detach(List<LocalAttachment> copies) => _store.write((database) async {
    for (final copy in copies) {
      // It may have been replaced meanwhile.
      await (database.update(database.localAttachments)..where((row) => row.file.equals(copy.file!))).write(
        const LocalAttachmentsCompanion(file: Value(null), fileSize: Value(0)),
      );
    }
  });

  /// Keep copies within [budget]. The newest stay.
  Future<void> _trim() async {
    var total = 0;
    final over = <LocalAttachment>[
      for (final copy in await _store.read((database) => _copies(database).get()))
        if ((total += copy.fileSize) > budget) copy,
    ];
    if (over.isEmpty) return;
    await _detach(over);
    await _forget([for (final copy in over) copy.file!]);
  }

  /// Delete those of [names] that no attachment uses. Whatever this cannot tell stays for [sweep].
  Future<void> _forget(Iterable<String> names) async {
    if (names.isEmpty) return;
    try {
      final used = await _store.read(
        (database) => (database.select(
          database.localAttachments,
        )..where((row) => row.file.isIn(names))).map((row) => row.file).get(),
      );
      for (final name in names.toSet().difference(used.toSet())) {
        await _files.delete(name);
      }
    } on Object {
      // Not worth failing a save over.
    }
  }

  /// Delete files that a crash left without an attachment. Another tab may be about to name one it
  /// just wrote, so recent ones stay.
  Future<void> sweep() async {
    try {
      await _forget(await _files.olderThan(const Duration(hours: 1)));
    } on Object {
      // The next start tries again.
    }
  }

  /// The bytes on this device, or null. With [opened], the owner is looking at them.
  Future<Uint8List?> read(LocalAttachment attachment, {bool opened = false}) async {
    final name = attachment.file;
    if (name == null) return null;
    final bytes = await _files.read(name);
    if (bytes != null && opened) {
      try {
        await _update(attachment, LocalAttachmentsCompanion(usedAt: Value(DateTime.now())));
      } on Object {
        // It is only the order in which copies go.
      }
    }
    return bytes;
  }

  /// Keep a copy of what the server sent, as far as there is room.
  Future<void> keep(LocalAttachment attachment, Uint8List bytes) async {
    if (bytes.length > budget) return;
    try {
      final name = await _write(bytes);
      final replaced = <String>[name];
      try {
        await _store.write((database) async {
          final current = await _find(database, attachment.garageId, attachment.clientId);
          if (current == null || current.syncStatus != SyncStatus.synced) return;
          if (current.file case final old?) replaced.add(old);
          await _change(
            database,
            current,
            LocalAttachmentsCompanion(file: Value(name), fileSize: Value(bytes.length), usedAt: Value(DateTime.now())),
          );
        });
      } finally {
        await _forget(replaced);
      }
      await _trim();
    } on Object {
      // The owner sees the file all the same.
    }
  }

  static Future<void> _change(LocalDatabase database, LocalAttachment row, LocalAttachmentsCompanion changes) =>
      (database.update(
        database.localAttachments,
      )..where((other) => other.garageId.equals(row.garageId) & other.clientId.equals(row.clientId))).write(changes);

  static Future<void> _delete(LocalDatabase database, LocalAttachment row) => (database.delete(
    database.localAttachments,
  )..where((other) => other.garageId.equals(row.garageId) & other.clientId.equals(row.clientId))).go();

  Future<void> _update(LocalAttachment row, LocalAttachmentsCompanion changes) =>
      _store.write((database) => _change(database, row, changes));

  /// Files the server has not confirmed, oldest first. With [refused], those it turned down too.
  /// A file waits until the server has the record it belongs to.
  Future<List<LocalAttachment>> waiting({required bool refused}) => _store.read((database) {
    final records = database.localRecords;
    return (database.select(database.localAttachments)
          ..where(
            (row) =>
                row.syncStatus.isInValues([SyncStatus.pending, if (refused) SyncStatus.failed]) &
                notExistsQuery(
                  database.select(records)..where(
                    (record) =>
                        record.garageId.equalsExp(row.garageId) &
                        record.clientId.equalsExp(row.recordClientId) &
                        record.syncStatus.equalsValue(SyncStatus.synced).not(),
                  ),
                ),
          )
          ..orderBy([(row) => OrderingTerm.asc(row.createdAt), (row) => OrderingTerm.asc(row.clientId)]))
        .get();
  });

  /// Note that [attachment] is about to be sent, and return what to send. Null when it is gone or
  /// already confirmed.
  Future<LocalAttachment?> beginAttempt(LocalAttachment attachment) => _store.write((database) async {
    final current = await _find(database, attachment.garageId, attachment.clientId);
    if (current == null || current.syncStatus == SyncStatus.synced) return null;
    await _change(database, current, LocalAttachmentsCompanion(attempts: Value(current.attempts + 1)));
    return current;
  });

  /// The server did not take it. It stays, and with [refused] waits for the owner.
  Future<void> endAttempt(LocalAttachment attachment, String error, {required bool refused}) =>
      _store.write((database) async {
        final current = await _find(database, attachment.garageId, attachment.clientId);
        if (current == null || current.syncStatus == SyncStatus.synced) return;
        await _change(
          database,
          current,
          LocalAttachmentsCompanion(
            syncStatus: Value(refused ? SyncStatus.failed : SyncStatus.pending),
            lastError: Value(error),
          ),
        );
      });

  /// The server has it. The copy here can go from now on.
  Future<void> accept(String garageId, Attachment answer) async {
    await _store.write((database) async {
      final before = await _find(database, garageId, answer.clientId);
      if (before == null) return;
      await _change(database, before, _confirmed(answer).copyWith(usedAt: Value(DateTime.now())));
    });
    await _trim();
  }

  static LocalAttachmentsCompanion _confirmed(Attachment answer) => LocalAttachmentsCompanion(
    vehicleId: Value(answer.vehicleId),
    recordClientId: Value(answer.recordClientId),
    kind: Value(answer.kind.value),
    name: Value(answer.name),
    size: Value(answer.size),
    syncStatus: const Value(SyncStatus.synced),
    lastError: const Value(null),
  );

  /// Take over what the server has. A file still waiting here is left alone: sending it again
  /// confirms it. Only what the server calls removed goes, because one it does not mention could
  /// also mean a server restored from an older backup.
  Future<bool> applyPages(
    List<ChangePage> pages,
    String? previous,
    HistorySummary? summary, {
    Set<String>? obsolete,
  }) async {
    final gone = <String>[];
    final applied = await _store.applyPages(pages, previous, summary, (database, page) async {
      final answer = page.files;
      final garageId = page.garageId;
      for (final id in page.removedRecords) {
        final key = 'undo:$garageId:$id';
        final marker = await (database.select(
          database.localMeta,
        )..where((row) => row.name.equals(key))).getSingleOrNull();
        if (marker == null) continue;
        if (marker.value.isNotEmpty) {
          // The DELETE may have committed without a response. Only the files
          // selected at capture were included in the owner's Undo.
          final ids = (jsonDecode(marker.value) as List<Object?>).cast<String>().toSet();
          gone.addAll(await _removeFiles(database, garageId, id, ids));
        }
        await database.delete(database.localMeta).delete(marker);
      }
      final ids = [...answer.removed, for (final file in answer.attachments) file.clientId];
      if (ids.isEmpty) return;
      final rows = await (database.select(
        database.localAttachments,
      )..where((row) => row.garageId.equals(garageId) & row.clientId.isIn(ids))).get();
      final known = {for (final row in rows) row.clientId: row};
      for (final clientId in answer.removed) {
        final row = known[clientId];
        if (row == null || row.syncStatus != SyncStatus.synced) continue;
        await _delete(database, row);
        if (row.file case final file?) gone.add(file);
      }
      final undone = await LocalStore.undone(database, garageId);
      for (final attachment in answer.attachments) {
        if (undone.contains(attachment.recordClientId)) continue;
        final before = known[attachment.clientId];
        if (_removed.contains(attachment.clientId)) continue;
        if (before == null) {
          await database
              .into(database.localAttachments)
              .insert(
                _confirmed(attachment).copyWith(
                  garageId: Value(garageId),
                  clientId: Value(attachment.clientId),
                  usedAt: Value(attachment.createdAt),
                  createdAt: Value(attachment.createdAt),
                ),
              );
        } else if (before.syncStatus == SyncStatus.synced &&
            (before.name != attachment.name || before.size != attachment.size)) {
          await _change(database, before, _confirmed(attachment));
        }
      }
    }, obsolete: obsolete);
    await _forget(gone);
    return applied;
  }

  /// Drop a file that was never sent. False when the server may have it, and has to be asked.
  Future<bool> discard(LocalAttachment attachment) async {
    final gone = await _store.write((database) async {
      final current = await _find(database, attachment.garageId, attachment.clientId);
      if (current != null && (current.attempts > 0 || current.syncStatus == SyncStatus.synced)) return null;
      if (current != null) await _delete(database, current);
      return [?current?.file];
    });
    if (gone == null) return false;
    await _forget(gone);
    return true;
  }

  /// Drop a file the server no longer has.
  Future<void> drop(LocalAttachment attachment) async {
    _removed.add(attachment.clientId);
    final file = await _store.write((database) async {
      final current = await _find(database, attachment.garageId, attachment.clientId);
      if (current != null) await _delete(database, current);
      return current?.file;
    });
    await _forget([?file]);
  }

  /// Update or reassign a refused record and keep every attached file linked to it.
  /// When the previous refusal was a client_id conflict, allocate a fresh client_id so
  /// the corrected entry can be submitted without colliding with the existing server row.
  Future<String?> resolveRefusedRecord(LocalRecord original, LocalRecord edit) => _store.write((database) async {
    if (original.syncStatus != SyncStatus.failed ||
        original.garageId != edit.garageId ||
        original.recordType != edit.recordType) {
      return null;
    }
    final current = await (database.select(
      database.localRecords,
    )..where((r) => r.garageId.equals(original.garageId) & r.clientId.equals(original.clientId))).getSingleOrNull();
    if (current == null || current != original) return null;
    final freshId = original.lastError == 'conflict';
    final nextId = freshId ? const Uuid().v4() : original.clientId;
    var noteJson = edit.noteJson;
    if (edit.vehicleId != original.vehicleId && edit.note?.relatedId != null) {
      final note = edit.note!;
      noteJson = jsonEncode(Note(tags: note.tags));
    }
    final updated = edit.copyWith(
      clientId: nextId,
      serverId: const Value(null),
      authorId: const Value(null),
      version: const Value(null),
      noteJson: Value(noteJson),
      // A reminder belongs to one vehicle too.
      completesJson: Value(edit.vehicleId == original.vehicleId ? edit.completesJson : null),
      syncStatus: SyncStatus.pending,
      attempts: 0,
      lastError: const Value(null),
      lastErrorFields: const Value(null),
    );
    if (nextId != original.clientId) {
      await database.delete(database.localRecords).delete(current);
      await database.into(database.localRecords).insert(updated.toCompanion(false));
    } else {
      await database.update(database.localRecords).replace(updated);
    }
    for (final file in await _of(database, original.garageId, original.clientId).get()) {
      await _change(
        database,
        file,
        LocalAttachmentsCompanion(
          vehicleId: Value(updated.vehicleId),
          recordClientId: Value(nextId),
          syncStatus: file.syncStatus == SyncStatus.failed ? const Value(SyncStatus.pending) : const Value.absent(),
          attempts: file.syncStatus == SyncStatus.failed ? const Value(0) : const Value.absent(),
          lastError: file.syncStatus == SyncStatus.failed ? const Value(null) : const Value.absent(),
        ),
      );
    }
    await database
        .into(database.localMeta)
        .insertOnConflictUpdate(LocalMetaCompanion.insert(name: 'last_vehicle', value: updated.vehicleId));
    return nextId;
  });

  /// Move a refused record and its attached files to another authorized active vehicle.
  Future<String?> reassignRefusedRecord(LocalRecord original, String vehicleId) =>
      resolveRefusedRecord(original, original.copyWith(vehicleId: vehicleId));

  /// Explicitly discard a refused record and every pending file attached to it. One this version
  /// cannot read may still wait for the pass that sets it aside.
  Future<bool> discardRefusedRecord(LocalRecord original) async {
    final gone = await _store.write((database) async {
      if (original.syncStatus != SyncStatus.failed && original.readable) return null;
      final current = await (database.select(
        database.localRecords,
      )..where((r) => r.garageId.equals(original.garageId) & r.clientId.equals(original.clientId))).getSingleOrNull();
      if (current == null || current != original) return null;
      final pending = {for (final row in await _of(database, original.garageId, original.clientId).get()) row.clientId};
      await database.delete(database.localRecords).delete(current);
      return _removeFiles(database, original.garageId, original.clientId, pending);
    });
    if (gone == null) return false;
    await _forget(gone);
    return true;
  }

  /// Queue a refused attachment again, allocating a fresh ID on client_id conflict.
  Future<bool> retryRefusedFile(LocalAttachment original) => _store.write((database) async {
    if (original.syncStatus != SyncStatus.failed) return false;
    final current = await _find(database, original.garageId, original.clientId);
    if (current == null || current != original) return false;
    if (original.lastError == 'conflict') {
      final next = current.copyWith(
        clientId: const Uuid().v4(),
        syncStatus: SyncStatus.pending,
        attempts: 0,
        lastError: const Value(null),
      );
      await _delete(database, current);
      await database.into(database.localAttachments).insert(next.toCompanion(false));
      return true;
    }
    await _change(
      database,
      current,
      const LocalAttachmentsCompanion(syncStatus: Value(SyncStatus.pending), lastError: Value(null)),
    );
    return true;
  });

  /// Move a refused standalone vehicle document to another authorized active vehicle.
  Future<bool> reassignRefusedFile(LocalAttachment original, String vehicleId) => _store.write((database) async {
    if (original.syncStatus != SyncStatus.failed || original.recordClientId != null) return false;
    final current = await _find(database, original.garageId, original.clientId);
    if (current == null || current != original) return false;
    if (original.lastError == 'conflict') {
      final next = current.copyWith(
        clientId: const Uuid().v4(),
        vehicleId: vehicleId,
        syncStatus: SyncStatus.pending,
        attempts: 0,
        lastError: const Value(null),
      );
      await _delete(database, current);
      await database.into(database.localAttachments).insert(next.toCompanion(false));
      return true;
    }
    await _change(
      database,
      current,
      LocalAttachmentsCompanion(
        vehicleId: Value(vehicleId),
        syncStatus: const Value(SyncStatus.pending),
        attempts: const Value(0),
        lastError: const Value(null),
      ),
    );
    return true;
  });

  /// Explicitly discard a refused attachment and reclaim its bytes on this device.
  Future<bool> discardRefusedFile(LocalAttachment original) async {
    final gone = await _store.write((database) async {
      if (original.syncStatus != SyncStatus.failed) return null;
      final current = await _find(database, original.garageId, original.clientId);
      if (current == null || current != original) return null;
      await _delete(database, current);
      return [?current.file];
    });
    if (gone == null) return false;
    await _forget(gone);
    return true;
  }

  /// Compare against the capture inside the same transaction that competes
  /// with beginAttempt. Null means the unsent record was cancelled locally.
  Future<LocalRecord?> beginUndo(NewRecord entry, String id, Set<String> files) async {
    final gone = <String>[];
    final result = await _store.write((database) async {
      final garage = entry.garageId;
      final current = await (database.select(
        database.localRecords,
      )..where((r) => r.garageId.equals(garage) & r.clientId.equals(id))).getSingleOrNull();
      if (current == null ||
          (current.syncStatus == SyncStatus.synced ? current.version != 1 : !entry.matches(current))) {
        return (false, current);
      }
      final rows = await _of(database, garage, id).get();
      if (rows.any((row) => !files.contains(row.clientId))) return (false, current);
      if (current.syncStatus == SyncStatus.synced) {
        if (rows.any((row) => row.syncStatus != SyncStatus.synced)) {
          await database
              .into(database.localMeta)
              .insertOnConflictUpdate(
                LocalMetaCompanion.insert(name: 'undo:$garage:$id', value: jsonEncode(files.toList())),
              );
        }
        return (true, current);
      }
      if (current.attempts > 0) return (true, current);
      gone.addAll(await _removeFiles(database, garage, id, files));
      await database.delete(database.localRecords).delete(current);
      return (true, null);
    });
    if (!result.$1) throw const RecordChanged();
    await _forget(gone);
    return result.$2;
  }

  /// A definite refusal leaves the owner in charge of every pending receipt.
  /// Do not clear another tab's guard for an acknowledged deletion.
  Future<void> refuseUndo(LocalRecord record) => _store.write((database) async {
    final key = 'undo:${record.garageId}:${record.clientId}';
    await (database.delete(database.localMeta)..where((row) => row.name.equals(key) & row.value.equals('').not())).go();
  });

  static Future<List<String>> _removeFiles(
    LocalDatabase database,
    String garage,
    String id,
    Set<String> pending,
  ) async {
    final gone = <String>[];
    for (final row in await _of(database, garage, id).get()) {
      if (row.syncStatus != SyncStatus.synced && !pending.contains(row.clientId)) continue;
      await _delete(database, row);
      if (row.file case final name?) gone.add(name);
    }
    return gone;
  }

  /// A local deletion must win the race with beginAttempt. A server deletion
  /// can reclaim confirmed copies, never a file another tab has just queued.
  Future<bool> dropRecord(LocalRecord original, {Set<String>? undoFiles}) async {
    final gone = await _store.write((database) async {
      final record = database.delete(database.localRecords)
        ..where((r) => r.garageId.equals(original.garageId) & r.clientId.equals(original.clientId));
      final current = await (database.select(
        database.localRecords,
      )..where((r) => r.garageId.equals(original.garageId) & r.clientId.equals(original.clientId))).getSingleOrNull();
      final unsent = original.syncStatus != SyncStatus.synced;
      if (unsent && (current != original || original.attempts != 0)) return null;
      if (!unsent && current != null && current.serverId != original.serverId) return null;
      final garage = original.garageId, id = original.clientId;
      if (undoFiles != null && current != null) {
        await database
            .into(database.localMeta)
            .insertOnConflictUpdate(LocalMetaCompanion.insert(name: 'undo:$garage:$id', value: ''));
      }
      final pending = unsent ? {for (final row in await _of(database, garage, id).get()) row.clientId} : undoFiles;
      await record.go();
      return _removeFiles(database, garage, id, pending ?? const {});
    });
    if (gone == null) return false;
    await _forget(gone);
    return true;
  }

  /// Drop everything of a vehicle its owner deleted for good.
  Future<void> dropVehicle(String vehicleId) async {
    final files = await _store.write((database) async {
      final rows = await (database.select(
        database.localAttachments,
      )..where((row) => row.vehicleId.equals(vehicleId))).get();
      for (final row in rows) {
        _removed.add(row.clientId);
        await _delete(database, row);
      }
      return [for (final row in rows) ?row.file];
    });
    await _forget(files);
  }
}

class RecordChanged implements Exception {
  const RecordChanged();
}
