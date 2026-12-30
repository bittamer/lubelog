import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';
// Marked experimental, and the only way to see the worker's own error. pubspec.yaml pins this version.
// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/common.dart' show SqlError, SqliteException;
import 'package:uuid/uuid.dart';

import '../api/generated/odometrix_api.dart';
import '../l10n/units.dart';
import 'local_database.dart';
import 'open_storage.dart' as platform;

export 'local_database.dart' show OtherAppVersion;

/// This browser offers no storage that keeps a confirmed save.
class StorageUnavailable implements Exception {
  const StorageUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'StorageUnavailable($reason)';
}

/// A submission in the owner's units. The record and any observation share one identity.
class NewRecord {
  NewRecord({
    this.fuel,
    this.charging,
    this.maintenance,
    this.description = '',
    required this.clientId,
    required this.garageId,
    required this.vehicleId,
    required DateTime occurredAt,
    this.value,
    this.unit,
    this.km,
    this.change = MeterChange.none,
    this.end,
    this.notes = '',
    this.expense,
    this.note,
    this.completes,
    this.totalAmount,
    this.currency = '',
  }) : occurredAt = DateTime.fromMillisecondsSinceEpoch(occurredAt.millisecondsSinceEpoch, isUtc: true);

  final String clientId, garageId, vehicleId, notes, currency;
  final DateTime occurredAt;
  final Decimal? value, km, end, totalAmount;
  final DistanceUnit? unit;
  final String description;
  final Fuel? fuel;
  String? get fuelJson => fuel == null ? null : jsonEncode(fuel!.toJson());
  final Charging? charging;
  String? get chargingJson => charging == null ? null : jsonEncode(charging!.toJson());
  final Maintenance? maintenance;
  String? get maintenanceJson => maintenance == null ? null : jsonEncode(maintenance);
  final MeterChange change;
  final Expense? expense;
  final Note? note;

  /// The reminders this visit or payment completes, as this device expects it.
  final Completed? completes;
  String? get completesJson => completes == null ? null : jsonEncode(completes!.toJson());
  String? get noteJson => note == null ? null : jsonEncode(note);
  RecordType get type => switch ((maintenance, expense, fuel, charging, note)) {
    (null, null, null, null, null) => RecordType.reading,
    (Maintenance(), null, null, null, null) => RecordType.maintenance,
    (null, Expense(), null, null, null) => RecordType.expense,
    (null, null, Fuel(), null, null) => RecordType.fuel,
    (null, null, null, Charging(), null) => RecordType.charging,
    (null, null, null, null, Note()) => RecordType.note,
    _ => throw StateError('One record cannot contain multiple detail types.'),
  };
  String? get expenseJson => expense == null ? null : jsonEncode(expense!.toJson());

  LocalRecord _local(String id) => LocalRecord(
    garageId: garageId,
    clientId: id,
    vehicleId: vehicleId,
    recordType: type.value,
    occurredAt: occurredAt,
    notes: notes,
    totalAmount: totalAmount?.toString(),
    currency: currency,
    fuelJson: fuelJson,
    chargingJson: chargingJson,
    expenseJson: expenseJson,
    description: description,
    noteJson: noteJson,
    completesJson: completesJson,
    maintenanceJson: maintenanceJson,
    enteredValue: value?.toString(),
    enteredUnit: unit,
    odometerKm: km?.toString(),
    meterChange: change,
    meterEnd: end?.toString(),
    syncStatus: SyncStatus.pending,
    attempts: 0,
    createdLocalAt: DateTime.now(),
  );

  LocalRecord correct(LocalRecord original) {
    final canReassign = original.syncStatus == SyncStatus.failed;
    if (clientId != original.clientId ||
        garageId != original.garageId ||
        (!canReassign && vehicleId != original.vehicleId) ||
        type.value != original.recordType) {
      throw ArgumentError('An edit cannot change record identity.');
    }
    return _local(clientId).copyWith(
      serverId: Value(original.serverId),
      version: Value(original.version),
      authorId: Value(original.authorId),
      createdLocalAt: original.createdLocalAt,
      attempts: original.attempts,
      syncStatus: original.syncStatus,
    );
  }

  bool matches(LocalRecord record) =>
      record.recordType == type.value &&
      record.vehicleId == vehicleId &&
      record.occurredAt == occurredAt &&
      record.description == description &&
      record.fuelJson == fuelJson &&
      record.chargingJson == chargingJson &&
      record.maintenanceJson == maintenanceJson &&
      record.enteredValue == value?.toString() &&
      record.enteredUnit == unit &&
      record.meterChange == change &&
      record.meterEnd == end?.toString() &&
      record.noteJson == noteJson &&
      sameCompletion(record.completes, completes) &&
      record.expenseJson == expenseJson &&
      record.currency == currency &&
      (record.totalAmount == null ? null : Decimal.parse(record.totalAmount!)) == totalAmount &&
      record.notes == notes;
}

class NewReading extends NewRecord {
  NewReading({
    required super.clientId,
    required super.garageId,
    required super.vehicleId,
    required super.occurredAt,
    required Decimal super.value,
    required DistanceUnit super.unit,
    required Decimal super.km,
    super.change,
    super.end,
    super.notes,
  });
}

class NewExpense extends NewRecord {
  NewExpense({
    required super.clientId,
    required super.garageId,
    required super.vehicleId,
    required super.occurredAt,
    required Expense super.expense,
    required Decimal super.totalAmount,
    required super.currency,
    super.completes,
    super.value,
    super.unit,
    super.km,
    super.notes,
  });
}

extension CompletingRecord on LocalRecord {
  Completed? get completes =>
      completesJson == null ? null : Completed.fromJson(jsonDecode(completesJson!) as Map<String, Object?>);
}

extension CameSecond on LocalRecord {
  /// The reminders something else had completed before this record arrived.
  String get takenTitles => [
    for (final row in completes?.reminders ?? const <CompletedReminder>[])
      if (row.outcome == CompletionOutcome.alreadyDone) row.title,
  ].join(', ');
}

/// Whether both name the same reminders on the same day. What came of them is the server's to say.
bool sameCompletion(Completed? a, Completed? b) =>
    a?.doneOn == b?.doneOn &&
    setEquals({...?a?.reminders.map((row) => row.reminderId)}, {...?b?.reminders.map((row) => row.reminderId)});

extension NoteRecord on LocalRecord {
  Note? get note => noteJson == null ? null : Note.fromJson(jsonDecode(noteJson!) as Map<String, Object?>);
}

extension ExpenseRecord on LocalRecord {
  Expense? get expense =>
      expenseJson == null ? null : Expense.fromJson(jsonDecode(expenseJson!) as Map<String, Object?>);
}

extension ReadableRecord on LocalRecord {
  /// Whether this version understands what another one stored. Without that it can neither show the
  /// record nor send it, and every screen that lists records would fail on it.
  bool get readable {
    try {
      // History and spending also parse numbers stored outside the detail JSON.
      for (final value in [totalAmount, enteredValue, odometerKm, meterEnd]) {
        if (value != null && Decimal.tryParse(value) == null) return false;
      }
      if (enteredValue != null && enteredUnit == null) return false;
      final body = switch (RecordType.fromJson(recordType)) {
        RecordType.reading => enteredValue,
        RecordType.fuel => fuel,
        RecordType.charging => _detail(chargingJson, Charging.fromJson),
        RecordType.maintenance => _detail(maintenanceJson, Maintenance.fromJson),
        RecordType.expense => totalAmount == null ? null : expense,
        RecordType.note => note,
      };
      // Read for its errors alone.
      final _ = completes;
      return body != null;
    } on Object {
      return false;
    }
  }

  static T? _detail<T>(String? body, T Function(Map<String, Object?> json) read) =>
      body == null ? null : read(jsonDecode(body) as Map<String, Object?>);
}

extension ErrorFieldsRecord on LocalRecord {
  Set<String> get errorFields {
    if (lastErrorFields == null) return const {};
    try {
      return (jsonDecode(lastErrorFields!) as List<Object?>).whereType<String>().toSet();
    } on Object {
      return const {};
    }
  }
}

typedef OpenStorage = Future<QueryExecutor> Function(String name);
final openStorageProvider = Provider<OpenStorage>((ref) => platform.openStorage);

/// One account's records on this device. Accounts that share a browser never share a database.
final localStoreProvider = Provider.autoDispose.family<LocalStore, String>((ref, accountId) {
  final store = LocalStore(ref.watch(openStorageProvider), accountId);
  ref.onDispose(store.close);
  return store;
});

typedef SyncCounts = ({int waiting, int refused, int files, int cached});

/// An account-wide snapshot, including refused entries and files blocked by a waiting record.
class PendingWork {
  const PendingWork(this.records, this.files, this.drafts);
  final List<LocalRecord> records;
  final List<LocalAttachment> files;
  final List<LocalMetaData> drafts;

  bool get isEmpty => records.isEmpty && files.isEmpty && drafts.isEmpty;

  bool matches(PendingWork other) =>
      setEquals(records.toSet(), other.records.toSet()) &&
      setEquals(files.toSet(), other.files.toSet()) &&
      setEquals(drafts.toSet(), other.drafts.toSet());
}

/// Owns the connection. A change either reaches storage or throws, and after any failed one the
/// connection is replaced, because SQLite may still hold in memory what storage never got.
///
/// Where an await stands between catching an error and throwing it on, keep the error and throw it by
/// name. There "rethrow" crashed the WebAssembly build and threw another error in the JavaScript one.
class LocalStore {
  LocalStore(this._open, String accountId) : _name = 'odometrix-$accountId';
  final OpenStorage _open;
  final String _name;

  Future<LocalDatabase>? _database;
  final _opened = StreamController<LocalDatabase>.broadcast();
  bool _closed = false, _worked = false;

  Future<LocalDatabase> _ready() {
    if (_closed) throw StateError('The store is closed.');
    return _database ??= _start().onError((Object error, trace) {
      _database = null;
      // Storage that worked before is full or broken now. The browser itself is fine.
      if (error is StorageUnavailable && _worked) error = StateError('Storage stopped working: ${error.reason}');
      Error.throwWithStackTrace(error, trace);
    });
  }

  /// Just after a reload, the page before may still hold the file for a moment. SQLite then reports an
  /// I/O error although everything is in it, or an older app still serves its tables from a shared
  /// worker, so wait before believing that.
  Future<LocalDatabase> _start() async {
    for (final pause in const [200, 600, 1200]) {
      try {
        return await _connect();
      } on OtherAppVersion catch (error) {
        if (error.stored > error.known) rethrow;
      } on Object catch (error) {
        // In a browser the database runs in a worker, which wraps its errors.
        final cause = error is DriftRemoteException ? error.remoteCause : error;
        if (cause is! SqliteException || cause.resultCode != SqlError.SQLITE_IOERR) rethrow;
      }
      await Future<void>.delayed(Duration(milliseconds: pause));
    }
    return _connect();
  }

  Future<LocalDatabase> _connect() async {
    final database = LocalDatabase(await _open(_name));
    try {
      // Drift opens on first use. Create or refuse the tables here instead. Drift also skips the
      // migration when another window holds the database open, so look at what is there.
      final row = await database.customSelect('PRAGMA user_version').getSingle();
      final stored = row.read<int>('user_version');
      if (stored != database.schemaVersion) throw OtherAppVersion(stored, database.schemaVersion);
    } on Object catch (error, trace) {
      // Drift's worker would keep serving a connection that failed to open.
      await _discard(database);
      final newer = database.newer;
      Error.throwWithStackTrace(newer == null ? error : OtherAppVersion(newer, database.schemaVersion), trace);
    }
    if (_closed) {
      await _discard(database);
      throw StateError('The store is closed.');
    }
    _worked = true;
    _opened.add(database);
    return database;
  }

  Future<void> close() async {
    _closed = true;
    final database = _database;
    unawaited(_opened.close());
    if (database == null) return;
    try {
      await _discard(await database);
    } on Object {
      // It never opened.
    }
  }

  static Future<void> _discard(LocalDatabase database) async {
    try {
      await database.close();
    } on Object {
      // A connection that failed may fail to close too. Nothing uses it any more.
    }
  }

  /// Change the database in one transaction. Returns once storage has it, and throws otherwise.
  Future<T> write<T>(Future<T> Function(LocalDatabase database) change) async {
    final opening = _ready();
    final database = await opening;
    try {
      return await database.transaction(() => change(database));
    } on Object catch (error, trace) {
      // Several changes can fail together. Only the first replaces the connection.
      if (identical(_database, opening)) {
        _database = null;
        await _discard(database);
        try {
          await _ready();
        } on Object {
          // Full storage can refuse even this. The next call tries again.
        }
      }
      Error.throwWithStackTrace(error, trace);
    }
  }

  /// Follow a query, also across a replaced connection.
  Stream<T> watch<T>(Stream<T> Function(LocalDatabase database) query) {
    final out = StreamController<T>();
    StreamSubscription<T>? rows;
    StreamSubscription<LocalDatabase>? openings;
    void follow(LocalDatabase database) {
      unawaited(rows?.cancel());
      rows = query(database).listen(out.add, onError: out.addError);
    }

    out
      ..onListen = () async {
        openings = _opened.stream.listen(follow);
        try {
          final database = await _ready();
          if (rows == null && !out.isClosed) follow(database);
        } on Object catch (error, trace) {
          if (!out.isClosed) out.addError(error, trace);
        }
      }
      ..onCancel = () async {
        await openings?.cancel();
        await rows?.cancel();
        unawaited(out.close());
      };
    return out.stream;
  }

  /// Read once, outside any transaction.
  Future<T> read<T>(Future<T> Function(LocalDatabase database) query) async => query(await _ready());

  /// Everything in the garage, newest first.
  Stream<List<LocalRecord>> watchRecords(String garageId) => watch(
    (database) =>
        (database.select(database.localRecords)
              ..where((record) => record.garageId.equals(garageId))
              ..orderBy([
                (record) => OrderingTerm.desc(record.occurredAt),
                (record) => OrderingTerm.desc(record.createdLocalAt),
              ]))
            .watch(),
  );

  /// Records of the garage that wait for the server and that this version cannot read. No list of
  /// records can show them, so they have a place of their own.
  Stream<List<LocalRecord>> watchUnreadable(String garageId) => watch(
    (database) =>
        (database.select(database.localRecords)
              ..where((row) => row.garageId.equals(garageId) & row.syncStatus.equalsValue(SyncStatus.synced).not())
              ..orderBy([(row) => OrderingTerm.desc(row.occurredAt)]))
            .watch()
            .map(
              (rows) => [
                for (final row in rows)
                  if (!row.readable) row,
              ],
            ),
  );

  static const _lastVehicle = 'last_vehicle', _lastSynced = 'last_synced_at';

  /// The vehicle of the last record saved here.
  Stream<String?> watchLastVehicle() => watch((database) => _meta(database, _lastVehicle).watchSingleOrNull());

  Stream<DateTime?> watchLastSynced() =>
      watch((database) => _meta(database, _lastSynced).watchSingleOrNull())
          .map((at) => at == null ? null : DateTime.parse(at));

  Future<void> markSynced(DateTime at) =>
      write((database) => _setMeta(database, _lastSynced, at.toUtc().toIso8601String()));

  static Selectable<String> _meta(LocalDatabase database, String name) =>
      (database.select(database.localMeta)..where((meta) => meta.name.equals(name))).map((meta) => meta.value);

  static Future<void> _setMeta(LocalDatabase database, String name, String value) =>
      database.into(database.localMeta).insertOnConflictUpdate(LocalMetaCompanion.insert(name: name, value: value));

  // Copies of what the server has. Losing one costs a download, so a copy that cannot be kept or read
  // counts as absent and never stops anything. ADR 18 explains what may be kept, and for how long.

  static const _garage = 'garage', _vehicles = 'vehicles', _reminders = 'reminders', _summary = 'summary';

  Future<Garage?> garage() => _copy(_garage, Garage.fromJson);
  Future<void> keepGarage(Garage garage) => _keepCopy(_garage, garage.toJson());

  /// Active and archived vehicles of this garage. Null when they were never here, which is not the
  /// same as an empty garage.
  Future<List<Vehicle>?> vehicles(String garageId) async {
    final kept = await _copy(_vehicles, (body) => body['garage_id'] == garageId ? VehicleList.fromJson(body) : null);
    return kept?.vehicles;
  }

  /// What this garage has to do. Null when it was never here, which is not the same as nothing.
  Future<List<Reminder>?> reminders(String garageId) async {
    final kept = await _copy(_reminders, (body) => body['garage_id'] == garageId ? ReminderList.fromJson(body) : null);
    return kept?.reminders;
  }

  Future<void> keepReminders(String garageId, List<Reminder> reminders) =>
      _keepCopy(_reminders, {...ReminderList(reminders: reminders).toJson(), 'garage_id': garageId});

  /// Photos of vehicles that left, and earlier versions, go with them.
  Future<void> keepVehicles(String garageId, List<Vehicle> vehicles) => _quietly(
    () => write((database) async {
      await _setMeta(
        database,
        _vehicles,
        jsonEncode({...VehicleList(vehicles: vehicles).toJson(), 'garage_id': garageId}),
      );
      final versions = [for (final vehicle in vehicles) ?vehicle.photoVersion];
      await (database.delete(database.localPhotos)..where((photo) => photo.version.isNotIn(versions))).go();
    }),
  );

  Future<Uint8List?> photo(String vehicleId, String version) => _quietly(() async {
    final database = await _ready();
    final photos = database.select(database.localPhotos)
      ..where((photo) => photo.vehicleId.equals(vehicleId) & photo.version.equals(version));
    return (await photos.getSingleOrNull())?.bytes;
  });

  Future<void> keepPhoto(String vehicleId, String version, Uint8List bytes) => _quietly(
    () => write(
      (database) => database
          .into(database.localPhotos)
          .insertOnConflictUpdate(LocalPhotosCompanion.insert(vehicleId: vehicleId, version: version, bytes: bytes)),
    ),
  );

  /// What the server's timeline held when it was last asked.
  Stream<HistorySummary?> watchSummary() =>
      watch((database) => _meta(database, _summary).watchSingleOrNull())
          .map((body) => body == null ? null : _parse(body, HistorySummary.fromJson));

  Future<void> keepSummary(HistorySummary summary) =>
      write((database) => _setMeta(database, _summary, jsonEncode(summary.toJson())));

  /// The vehicle is gone for good. What still waits for the server stays.
  Future<void> forgetVehicle(String vehicleId) => _quietly(
    () => write((database) async {
      await (database.delete(
        database.localRecords,
      )..where((row) => row.vehicleId.equals(vehicleId) & row.syncStatus.equalsValue(SyncStatus.synced))).go();
    }),
  );

  // Coalesce input while SQLite is busy. Keep at most one waiting snapshot per
  // form, including when every keystroke would otherwise rewrite a large receipt.
  final _draftWrites = <String, Future<void>>{};
  final _latest = <String, Map<String, Object?>>{};

  Future<void> saveDraft(String garageId, String id, Map<String, Object?> values) {
    final name = 'draft:$garageId:$id';
    _latest[name] = values;
    return _draftWrites[name] ??= _flushDraft(name);
  }

  Future<void> _flushDraft(String name) async {
    try {
      while (_latest.containsKey(name)) {
        await write((db) => _setMeta(db, name, jsonEncode(_latest.remove(name)!)));
      }
    } finally {
      _latest.remove(name);
      _draftWrites.remove(name);
    }
  }

  Future<void> _finishDraft(String name) async {
    // A failed autosave is reported in the form. The explicit save can still succeed.
    final pending = _draftWrites[name];
    if (pending != null) await _quietly(() => pending);
  }

  /// Repeat must not overwrite a draft, even when another tab has just created one.
  Future<bool> startDraft(String garageId, String id, Map<String, Object?> values) => write((database) async {
    final name = 'draft:$garageId:$id';
    if (await _meta(database, name).getSingleOrNull() != null) return false;
    await _setMeta(database, name, jsonEncode(values));
    return true;
  });

  Future<Map<String, Object?>?> draft(String garageId, String id) async {
    await _finishDraft('draft:$garageId:$id');
    return read((database) async {
      final body = await _meta(database, 'draft:$garageId:$id').getSingleOrNull();
      return body == null ? null : jsonDecode(body) as Map<String, Object?>;
    });
  }

  Future<void> discardDraft(String garageId, String id) async {
    await _finishDraft('draft:$garageId:$id');
    await write((database) async {
      await (database.delete(database.localMeta)..where((row) => row.name.equals('draft:$garageId:$id'))).go();
    });
  }

  /// Counts must still work after clearing the garage and reopening offline.
  Stream<SyncCounts> watchSyncCounts() => watch(
    (db) => db
        .customSelect(
          '''
    SELECT count(*) FILTER (WHERE sync_status = 'pending') AS waiting,
           count(*) FILTER (WHERE sync_status = 'failed') AS refused,
           count(file_size) FILTER (WHERE sync_status != 'synced') AS files,
           coalesce(sum(file_size) FILTER (WHERE sync_status = 'synced'), 0) AS cached
    FROM (SELECT sync_status, NULL AS file_size FROM local_records WHERE sync_status != 'synced'
          UNION ALL SELECT sync_status, file_size FROM local_attachments)
    ''',
          readsFrom: {db.localRecords, db.localAttachments},
        )
        .watchSingle()
        .map(
          (row) => (
            waiting: row.read<int>('waiting'),
            refused: row.read<int>('refused'),
            files: row.read<int>('files'),
            cached: row.read<int>('cached'),
          ),
        ),
  );

  /// Free SQLite pages for a pending save before sacrificing offline history.
  Future<bool> evictPhotos() => write((db) async => await db.delete(db.localPhotos).go() > 0);

  Future<bool> evictHistory() => write((db) async {
    final count = await (db.delete(db.localRecords)..where((r) => r.syncStatus.equalsValue(SyncStatus.synced))).go();
    if (count == 0) return false;
    await (db.delete(db.localMeta)..where((r) => r.name.like('cursor:%') | r.name.isIn([_lastSynced, _summary]))).go();
    return true;
  });

  // Only known server copies may be reclaimed. New local work survives by default.
  static Expression<bool> _replaceable($LocalMetaTable row) =>
      row.name.isIn([_garage, _vehicles, _reminders, _summary, _lastVehicle, _lastSynced]) | row.name.like('cursor:%');

  static Future<PendingWork> _pending(LocalDatabase db) async => PendingWork(
    await (db.select(db.localRecords)..where((r) => r.syncStatus.equalsValue(SyncStatus.synced).not())).get(),
    await (db.select(db.localAttachments)..where((r) => r.syncStatus.equalsValue(SyncStatus.synced).not())).get(),
    // Undo guards and reviewed duplicate pairs are local bookkeeping, not drafts or exportable work.
    await (db.select(
      db.localMeta,
    )..where((r) => _replaceable(r).not() & r.name.like('undo:%').not() & r.name.like('kept_pair:%').not())).get(),
  );

  Future<PendingWork> pendingWork() async {
    await Future.wait(_draftWrites.values.toList());
    return read((db) => db.transaction(() => _pending(db)));
  }

  /// Reset the cursor with the history. Recheck explicit discard consent in this transaction,
  /// so work saved while the owner was deciding or the server was answering always survives.
  Future<bool> clearCopies({PendingWork? discard, Future<void> Function(String)? removeCopy}) => write((db) async {
    final erase = discard != null && discard.matches(await _pending(db));
    final copies = db.select(db.localAttachments)
      ..where((row) => row.syncStatus.equalsValue(SyncStatus.synced) & row.file.isNotNull());
    for (final copy in await copies.get()) {
      // Even if commit fails, a missing confirmed copy can always be fetched again.
      if (removeCopy == null) throw StateError('Clear attachment copies through AttachmentStore.');
      await removeCopy(copy.file!);
    }
    final files = db.delete(db.localAttachments);
    final records = db.delete(db.localRecords);
    final meta = db.delete(db.localMeta);
    if (!erase) {
      files.where((row) => row.syncStatus.equalsValue(SyncStatus.synced));
      records.where((row) => row.syncStatus.equalsValue(SyncStatus.synced));
      meta.where(_replaceable);
    }
    await files.go();
    await records.go();
    await meta.go();
    await db.delete(db.localPhotos).go();
    return discard == null || erase;
  });

  Future<T?> _copy<T>(String name, T? Function(Map<String, Object?> body) read) => _quietly(() async {
    final body = await _meta(await _ready(), name).getSingleOrNull();
    return body == null ? null : _parse(body, read);
  });

  Future<void> _keepCopy(String name, Map<String, Object?> body) =>
      _quietly(() => write((database) => _setMeta(database, name, jsonEncode(body))));

  /// Null for a copy that another version of the app wrote differently.
  static T? _parse<T>(String body, T? Function(Map<String, Object?> body) read) {
    try {
      return read(jsonDecode(body) as Map<String, Object?>);
    } on Object {
      return null;
    }
  }

  static Future<T?> _quietly<T>(Future<T?> Function() use) async {
    try {
      return await use();
    } on Object {
      return null;
    }
  }

  static Future<LocalRecord?> _find(LocalDatabase database, String garageId, String clientId) => (database.select(
    database.localRecords,
  )..where((record) => record.garageId.equals(garageId) & record.clientId.equals(clientId))).getSingleOrNull();

  Future<String> addReading(NewReading reading) => addRecord(reading);

  /// Store an entry that waits for the server, and return the id it waits under. Returns only once
  /// it is in storage. Throws otherwise, and trying again with the same [NewRecord.clientId] is safe.
  ///
  /// [alongside] saves what belongs to the entry in the same transaction, and [complete] tells
  /// whether storage already holds all of that.
  Future<String> addRecord(
    NewRecord entry, {
    String? draftId,
    Future<void> Function(LocalDatabase database, String clientId)? alongside,
    Future<bool> Function(LocalDatabase database, String clientId)? complete,
  }) async {
    if (draftId != null) await _finishDraft('draft:${entry.garageId}:$draftId');
    try {
      return await write((database) async {
        final clientId = await _add(database, entry);
        await alongside?.call(database, clientId);
        if (draftId != null) {
          final name = 'draft:${entry.garageId}:$draftId';
          await (database.delete(database.localMeta)..where((row) => row.name.equals(name))).go();
        }
        return clientId;
      });
    } on Object catch (error, trace) {
      // Storage may have it with only the answer lost.
      try {
        final database = await _ready();
        final stored = await _find(database, entry.garageId, entry.clientId);
        if (stored != null && entry.matches(stored) && (await complete?.call(database, entry.clientId) ?? true)) {
          return entry.clientId;
        }
      } on Object {
        // Nothing can be read back, so nothing is confirmed.
      }
      Error.throwWithStackTrace(error, trace);
    }
  }

  Future<String> _add(LocalDatabase database, NewRecord entry) async {
    var clientId = entry.clientId;
    final before = await _find(database, entry.garageId, clientId);
    if (before != null && (before.attempts > 0 || before.syncStatus == SyncStatus.synced)) {
      if (entry.matches(before)) return clientId;
      // An earlier try got further than it seemed, and the server may have that version by now.
      clientId = const Uuid().v4();
    }
    await database.into(database.localRecords).insertOnConflictUpdate(_whole(entry._local(clientId)));
    await _setMeta(database, _lastVehicle, entry.vehicleId);
    return clientId;
  }

  /// Compare the entire snapshot inside the same transaction as beginAttempt.
  Future<bool> correctUnsent(LocalRecord original, LocalRecord edit) => write((database) async {
    if (original.syncStatus != SyncStatus.pending ||
        original.attempts != 0 ||
        original.clientId != edit.clientId ||
        original.garageId != edit.garageId ||
        await _find(database, original.garageId, original.clientId) != original) {
      return false;
    }
    await database.update(database.localRecords).replace(edit);
    return true;
  });

  static String _draftKey(LocalRecord row) => 'correction:${row.garageId}:${row.clientId}';

  Future<void> preserveCorrection(LocalRecord edit) =>
      write((database) => _setMeta(database, _draftKey(edit), jsonEncode(edit.toJson())));

  static LocalRecord _readCorrection(Map<String, Object?> json) {
    // Drift's JSON decoder returns local time. Match the UTC values read from SQLite.
    final row = LocalRecord.fromJson(json);
    return row.copyWith(occurredAt: row.occurredAt.toUtc(), createdLocalAt: row.createdLocalAt.toUtc());
  }

  Stream<Map<String, LocalRecord>> watchCorrections(String garageId) => watch(
    (database) =>
        (database.select(database.localMeta)..where((row) => row.name.like('correction:$garageId:%'))).watch().map(
          (rows) => {
            for (final draft in rows.map((row) => _parse(row.value, _readCorrection)).nonNulls) draft.clientId: draft,
          },
        ),
  );

  Future<void> forgetCorrection(LocalRecord record) => write((database) async {
    await (database.delete(database.localMeta)..where((row) => row.name.equals(_draftKey(record)))).go();
  });

  static (String, String) _orderedPair(String a, String b) => a.compareTo(b) <= 0 ? (a, b) : (b, a);

  static String _keptPairKey(String garageId, String a, String b) {
    final (first, second) = _orderedPair(a, b);
    return 'kept_pair:$garageId:$first:$second';
  }

  /// Pairs of independently entered records the owner explicitly chose to keep together.
  Stream<Set<(String, String)>> watchKeptPairs(String garageId) {
    final prefix = 'kept_pair:$garageId:';
    return watch(
      (database) =>
          (database.select(database.localMeta)..where((row) => row.name.like('$prefix%'))).watch().map((rows) {
            final pairs = <(String, String)>{};
            for (final row in rows) {
              final rest = row.name.substring(prefix.length);
              final cut = rest.indexOf(':');
              if (cut > 0 && cut < rest.length - 1) {
                pairs.add(_orderedPair(rest.substring(0, cut), rest.substring(cut + 1)));
              }
            }
            return pairs;
          }),
    );
  }

  Future<void> keepBoth(String garageId, String firstClientId, String secondClientId) =>
      write((database) => _setMeta(database, _keptPairKey(garageId, firstClientId, secondClientId), '1'));

  /// Queue a refused record again without changing its content.
  Future<bool> retryRefused(LocalRecord original) => write((database) async {
    if (original.syncStatus != SyncStatus.failed) return false;
    final current = await _find(database, original.garageId, original.clientId);
    if (current == null || current != original) return false;
    await _update(
      database,
      current,
      const LocalRecordsCompanion(
        syncStatus: Value(SyncStatus.pending),
        lastError: Value(null),
        lastErrorFields: Value(null),
      ),
    );
    return true;
  });

  /// The version of the app that set the record aside could not read it.
  static const incompatible = 'incompatible';

  /// Records the server has not confirmed, oldest first. With [refused], those it turned down too.
  /// Those no server ever saw because an earlier app could not read them always get another look.
  Future<List<LocalRecord>> waiting({required bool refused}) async {
    final database = await _ready();
    return (database.select(database.localRecords)
          ..where(
            (record) =>
                record.syncStatus.isInValues([SyncStatus.pending, if (refused) SyncStatus.failed]) |
                (record.syncStatus.equalsValue(SyncStatus.failed) & record.lastError.equals(incompatible)),
          )
          ..orderBy([(record) => OrderingTerm.asc(record.createdLocalAt)]))
        .get();
  }

  /// Note that [record] is about to be sent, and return what to send. Null when another tab was
  /// faster and the server already confirmed it.
  Future<LocalRecord?> beginAttempt(LocalRecord record) => write((database) async {
    final current = await _find(database, record.garageId, record.clientId);
    if (current == null || current.syncStatus == SyncStatus.synced) return null;
    await _update(database, current, LocalRecordsCompanion(attempts: Value(current.attempts + 1)));
    return current;
  });

  /// The server did not take [record]. It stays, and with [refused] waits for the owner.
  Future<void> endAttempt(LocalRecord record, String error, {required bool refused, Set<String> fields = const {}}) =>
      write((database) async {
        final current = await _find(database, record.garageId, record.clientId);
        if (current == null || current.syncStatus == SyncStatus.synced) return;
        final encoded = fields.isEmpty ? null : jsonEncode(fields.toList()..sort());
        await _update(
          database,
          current,
          LocalRecordsCompanion(
            syncStatus: Value(refused ? SyncStatus.failed : SyncStatus.pending),
            lastError: Value(error),
            lastErrorFields: Value(encoded),
          ),
        );
      });

  static Future<void> _update(LocalDatabase database, LocalRecord record, LocalRecordsCompanion changes) =>
      (database.update(
        database.localRecords,
      )..where((row) => row.garageId.equals(record.garageId) & row.clientId.equals(record.clientId))).write(changes);

  /// Keep the server's own answer to a record that was sent.
  Future<void> accept(TimelineRecord answer, {bool correction = false}) => write((database) async {
    final before = await _find(database, answer.garageId, answer.clientId);
    // A later feed page or another tab may already have removed this row.
    if (before == null || (correction && before.serverId != answer.id)) return;
    if ((before.version ?? 0) > answer.version) return;
    await database.into(database.localRecords).insertOnConflictUpdate(_whole(_copyOf(answer, before)));
  });

  /// A vehicle history fetched on demand can race a deletion on the feed. Only apply
  /// it at the position from which it was requested, otherwise ask again.
  Future<bool> mergeHistory(String garageId, String? previous, List<TimelineRecord> records, HistorySummary summary) =>
      write((database) async {
        if (await _meta(database, 'cursor:$garageId').getSingleOrNull() != previous) return false;
        await _merge(database, garageId, records, vehicleId: records.firstOrNull?.vehicleId);
        await _setMeta(database, _summary, jsonEncode(summary.toJson()));
        return true;
      });

  Future<String?> cursor(String garageId) => read((database) => _meta(database, 'cursor:$garageId').getSingleOrNull());

  /// Only copies already confirmed before a rebuild can be obsolete. A submission accepted
  /// during the download might not appear until the following incremental page.
  Future<Set<String>> syncedIds(String garageId) => read((database) async {
    final rows = database.select(database.localRecords)
      ..where((row) => row.garageId.equals(garageId) & row.syncStatus.equalsValue(SyncStatus.synced));
    return (await rows.map((row) => row.clientId).get()).toSet();
  });

  /// One incremental page or an entire replacement. A late answer must never undo another
  /// tab's progress or put copies back after sign-out.
  Future<bool> applyPages(
    List<ChangePage> pages,
    String? previous,
    HistorySummary? summary,
    Future<void> Function(LocalDatabase database, ChangePage page) mergeFiles, {
    Set<String>? obsolete,
  }) => write((database) async {
    final garageId = pages.last.garageId;
    final key = 'cursor:$garageId';
    if (await _meta(database, key).getSingleOrNull() != previous) return false;
    if (obsolete != null && obsolete.isNotEmpty) {
      // The whole garage can exceed SQLite's parameter limit.
      await database.batch((batch) {
        for (final id in obsolete) {
          batch.deleteWhere(
            database.localRecords,
            (row) =>
                row.garageId.equals(garageId) & row.clientId.equals(id) & row.syncStatus.equalsValue(SyncStatus.synced),
          );
        }
      });
    }
    for (final page in pages) {
      await _merge(database, garageId, page.records, replacement: obsolete != null);
      if (page.removedRecords.isNotEmpty) {
        await (database.delete(database.localRecords)..where(
              (row) =>
                  row.garageId.equals(garageId) &
                  row.clientId.isIn(page.removedRecords) &
                  row.syncStatus.equalsValue(SyncStatus.synced),
            ))
            .go();
      }
      await mergeFiles(database, page);
    }
    if (summary != null) await _setMeta(database, _summary, jsonEncode(summary.toJson()));
    await _setMeta(database, key, pages.last.cursor);
    return true;
  });

  /// An acknowledged Undo may be newer than a page or vehicle history in flight.
  /// The matching feed tombstone retires this guard when the cursor catches up.
  static Future<Set<String>> undone(LocalDatabase database, String garageId) async {
    final prefix = 'undo:$garageId:';
    final rows = database.select(database.localMeta)..where((row) => row.name.like('$prefix%') & row.value.equals(''));
    return (await rows.get()).map((row) => row.name.substring(prefix.length)).toSet();
  }

  /// A pending record can only be confirmed by the answer to its own submission.
  static Future<void> _merge(
    LocalDatabase database,
    String garageId,
    List<TimelineRecord> records, {
    String? vehicleId,
    bool replacement = false,
  }) async {
    if (records.isEmpty) return;
    // An on-demand history can be too large for SQLite's parameter limit. Only a feed page
    // has a bounded number of keys.
    final query = database.select(database.localRecords)..where((row) => row.garageId.equals(garageId));
    if (vehicleId != null) {
      query.where((row) => row.vehicleId.equals(vehicleId));
    } else {
      query.where((row) => row.clientId.isIn(records.map((record) => record.clientId)));
    }
    final removed = await undone(database, garageId);
    final here = await query.get();
    final known = {for (final record in here) record.clientId: record};
    final changed = [
      for (final record in records)
        if (!removed.contains(record.clientId))
          if (known[record.clientId] case final before
              when before == null ||
                  before.syncStatus == SyncStatus.synced && (replacement || (before.version ?? 0) <= record.version))
            if (_copyOf(record, before) case final copy when copy != before) _whole(copy),
    ];
    await database.batch((batch) => batch.insertAllOnConflictUpdate(database.localRecords, changed));
  }

  /// Every column, null ones too. Otherwise an update would keep what they held before.
  static LocalRecordsCompanion _whole(LocalRecord record) => record.toCompanion(false);

  static LocalRecord _copyOf(TimelineRecord record, LocalRecord? before) => LocalRecord(
    garageId: record.garageId,
    clientId: record.clientId,
    serverId: record.id,
    vehicleId: record.vehicleId,
    recordType: record.recordType.value,
    occurredAt: _milliseconds(record.occurredAt),
    description: record.description,
    notes: record.notes,
    totalAmount: _exact(record.totalAmount),
    maintenanceJson: record.maintenance == null ? null : jsonEncode(record.maintenance),
    fuelJson: record.fuel == null ? null : jsonEncode(record.fuel!.toJson()),
    chargingJson: record.charging == null ? null : jsonEncode(record.charging!.toJson()),
    noteJson: record.note == null ? null : jsonEncode(record.note),
    completesJson: record.completes == null ? null : jsonEncode(record.completes!.toJson()),
    expenseJson: record.expense == null ? null : jsonEncode(record.expense!.toJson()),
    currency: record.currency,
    authorId: record.authorId,
    version: record.version,
    enteredValue: _exact(record.reading?.enteredValue),
    enteredUnit: DistanceUnit.values.asNameMap()[record.reading?.enteredUnit.value],
    odometerKm: _exact(record.reading?.odometerKm),
    meterChange: record.reading?.meterChange ?? MeterChange.none,
    meterEnd: _exact(record.reading?.meterEndValue),
    syncStatus: SyncStatus.synced,
    attempts: before?.attempts ?? 0,
    createdLocalAt: before?.createdLocalAt ?? _milliseconds(record.createdAt),
  );

  static DateTime _milliseconds(DateTime at) =>
      DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch, isUtc: true);

  /// The API writes 18742.0 for 18742.
  static String? _exact(String? number) => number == null ? null : '${Decimal.parse(number)}';
}

extension FuelRecord on LocalRecord {
  Fuel? get fuel => fuelJson == null ? null : Fuel.fromJson(jsonDecode(fuelJson!) as Map<String, Object?>);
}
