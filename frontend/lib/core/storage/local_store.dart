import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../api/generated/odometrix_api.dart';
import '../l10n/units.dart';
import 'local_database.dart';
import 'open_storage.dart' as platform;

/// This browser offers no storage that keeps a confirmed save.
class StorageUnavailable implements Exception {
  const StorageUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'StorageUnavailable($reason)';
}

/// A reading as the owner entered it, before the server has seen it.
class NewReading {
  NewReading({
    required this.clientId,
    required this.garageId,
    required this.vehicleId,
    required DateTime occurredAt,
    required this.value,
    required this.unit,
    required this.km,
    this.notes = '',
  }) : occurredAt = DateTime.fromMillisecondsSinceEpoch(occurredAt.millisecondsSinceEpoch, isUtc: true);

  final String clientId, garageId, vehicleId, notes;
  final DateTime occurredAt;
  final Decimal value, km;
  final DistanceUnit unit;

  bool matches(LocalRecord record) =>
      record.vehicleId == vehicleId &&
      record.occurredAt == occurredAt &&
      record.enteredValue == '$value' &&
      record.enteredUnit == unit &&
      record.notes == notes;
}

typedef OpenStorage = Future<QueryExecutor> Function(String name);
final openStorageProvider = Provider<OpenStorage>((ref) => platform.openStorage);

/// One account's records on this device. Accounts that share a browser never share a database.
final localStoreProvider = Provider.autoDispose.family<LocalStore, String>((ref, accountId) {
  final store = LocalStore(ref.watch(openStorageProvider), accountId);
  ref.onDispose(store.close);
  return store;
});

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

  Future<LocalDatabase> _start() async {
    final database = LocalDatabase(await _open(_name));
    try {
      // Drift opens on first use. Create or refuse the tables here instead.
      await database.customSelect('SELECT 1').get();
    } on Object catch (error, trace) {
      // Drift's worker would keep serving a connection that failed to open.
      await _discard(database);
      Error.throwWithStackTrace(error, trace);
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

  static Future<LocalRecord?> _find(LocalDatabase database, String garageId, String clientId) => (database.select(
    database.localRecords,
  )..where((record) => record.garageId.equals(garageId) & record.clientId.equals(clientId))).getSingleOrNull();

  /// Store a reading that waits for the server, and return the id it waits under. Returns only once
  /// it is in storage. Throws otherwise, and trying again with the same [NewReading.clientId] is safe.
  ///
  /// [alongside] saves what belongs to the reading in the same transaction, and [complete] tells
  /// whether storage already holds all of that.
  Future<String> addReading(
    NewReading reading, {
    Future<void> Function(LocalDatabase database, String clientId)? alongside,
    Future<bool> Function(LocalDatabase database, String clientId)? complete,
  }) async {
    try {
      return await write((database) async {
        final clientId = await _add(database, reading);
        await alongside?.call(database, clientId);
        return clientId;
      });
    } on Object catch (error, trace) {
      // Storage may have it with only the answer lost.
      try {
        final database = await _ready();
        final stored = await _find(database, reading.garageId, reading.clientId);
        if (stored != null && reading.matches(stored) && (await complete?.call(database, reading.clientId) ?? true)) {
          return reading.clientId;
        }
      } on Object {
        // Nothing can be read back, so nothing is confirmed.
      }
      Error.throwWithStackTrace(error, trace);
    }
  }

  Future<String> _add(LocalDatabase database, NewReading reading) async {
    var clientId = reading.clientId;
    final before = await _find(database, reading.garageId, clientId);
    if (before != null && before.attempts > 0) {
      if (reading.matches(before)) return clientId;
      // An earlier try got further than it seemed, and the server may have that version by now.
      clientId = const Uuid().v4();
    }
    await database
        .into(database.localRecords)
        .insertOnConflictUpdate(
          LocalRecordsCompanion.insert(
            garageId: reading.garageId,
            clientId: clientId,
            vehicleId: reading.vehicleId,
            recordType: RecordType.reading.value,
            occurredAt: reading.occurredAt,
            notes: Value(reading.notes),
            enteredValue: Value('${reading.value}'),
            enteredUnit: Value(reading.unit),
            odometerKm: Value('${reading.km}'),
            syncStatus: SyncStatus.pending,
            createdLocalAt: DateTime.now(),
          ),
        );
    await _setMeta(database, _lastVehicle, reading.vehicleId);
    return clientId;
  }

  /// Records the server has not confirmed, oldest first. With [refused], those it turned down too.
  Future<List<LocalRecord>> waiting({required bool refused}) async {
    final database = await _ready();
    return (database.select(database.localRecords)
          ..where((record) => record.syncStatus.isInValues([SyncStatus.pending, if (refused) SyncStatus.failed]))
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
  Future<void> endAttempt(LocalRecord record, String error, {required bool refused}) => write((database) async {
    final current = await _find(database, record.garageId, record.clientId);
    if (current == null || current.syncStatus == SyncStatus.synced) return;
    await _update(
      database,
      current,
      LocalRecordsCompanion(
        syncStatus: Value(refused ? SyncStatus.failed : SyncStatus.pending),
        lastError: Value(error),
      ),
    );
  });

  static Future<void> _update(LocalDatabase database, LocalRecord record, LocalRecordsCompanion changes) =>
      (database.update(
        database.localRecords,
      )..where((row) => row.garageId.equals(record.garageId) & row.clientId.equals(record.clientId))).write(changes);

  /// Keep the server's own answer to a record that was sent.
  Future<void> accept(TimelineRecord answer) => write((database) async {
    final before = await _find(database, answer.garageId, answer.clientId);
    await database.into(database.localRecords).insertOnConflictUpdate(_whole(_copyOf(answer, before)));
  });

  /// Take over what the server has. A record still waiting here is left alone, even if the server
  /// already knows it: sending it again confirms it. Nothing is removed, because a missing record
  /// could also mean a server restored from an older backup.
  Future<void> merge(String garageId, List<TimelineRecord> records) => write((database) async {
    final here = await (database.select(database.localRecords)..where((row) => row.garageId.equals(garageId))).get();
    final known = {for (final record in here) record.clientId: record};
    final changed = [
      for (final record in records)
        if (known[record.clientId] case final before when before == null || before.syncStatus == SyncStatus.synced)
          if (_copyOf(record, before) case final copy when copy != before) _whole(copy),
    ];
    await database.batch((batch) => batch.insertAllOnConflictUpdate(database.localRecords, changed));
  });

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
    totalAmount: record.totalAmount,
    currency: record.currency,
    authorId: record.authorId,
    version: record.version,
    enteredValue: _exact(record.reading?.enteredValue),
    enteredUnit: DistanceUnit.values.asNameMap()[record.reading?.enteredUnit.value],
    odometerKm: _exact(record.reading?.odometerKm),
    syncStatus: SyncStatus.synced,
    attempts: before?.attempts ?? 0,
    createdLocalAt: before?.createdLocalAt ?? _milliseconds(record.createdAt),
  );

  static DateTime _milliseconds(DateTime at) =>
      DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch, isUtc: true);

  /// The API writes 18742.0 for 18742.
  static String? _exact(String? number) => number == null ? null : '${Decimal.parse(number)}';
}
