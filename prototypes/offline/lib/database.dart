import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

part 'database.g.dart';

const databaseName = 'odometrix-prototype';

/// `pending` until the server acknowledges the permanent [id].
class Entries extends Table {
  TextColumn get id => text()();
  TextColumn get vehicle => text()();
  IntColumn get recordedAt => integer()();
  IntColumn get odometerKm => integer()();
  TextColumn get note => text().nullable()();
  TextColumn get state => text().withDefault(const Constant('pending'))();
  // Added in version 2.
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Metadata only. Bytes live in the separate file store under [id].
class Attachments extends Table {
  TextColumn get id => text()();
  TextColumn get entryId => text().references(Entries, #id)();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  IntColumn get byteLength => integer()();
  TextColumn get sha256 => text()();
  BoolColumn get uploaded => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Entries, Attachments])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e, {this.interruptMigration = false});

  /// Test hook: fail between two migration steps.
  final bool interruptMigration;

  @override
  int get schemaVersion => 2;

  static const _historyIndex =
      'CREATE INDEX entries_history ON entries (vehicle, recorded_at DESC, id)';

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(_historyIndex);
    },
    onUpgrade: (m, from, to) => transaction(() async {
      if (from < 2) {
        await m.addColumn(entries, entries.attempts);
        if (interruptMigration) throw StateError('Migration interrupted');
        await m.addColumn(entries, entries.lastError);
        await m.createTable(attachments);
        await customStatement(_historyIndex);
      }
      // Drift writes user_version only after this callback commits. Writing it
      // inside the transaction closes the gap in which a crash would leave new
      // columns with the old version, and break every later start.
      await customStatement('PRAGMA user_version = $to');
    }),
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Drift's OPFS file system flushes the marker that retires a rollback
      // journal only at this level. Without it a power cut could undo the last
      // confirmed entry.
      await customStatement('PRAGMA synchronous = EXTRA');
    },
  );
}

/// The schema an earlier release would have left behind, used to exercise a real
/// upgrade of browser storage.
class LegacyV1Database extends GeneratedDatabase {
  LegacyV1Database(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => customStatement('''
      CREATE TABLE entries (
        id TEXT NOT NULL PRIMARY KEY,
        vehicle TEXT NOT NULL,
        recorded_at INTEGER NOT NULL,
        odometer_km INTEGER NOT NULL,
        note TEXT NULL,
        state TEXT NOT NULL DEFAULT 'pending')'''),
  );

  /// Synthetic synchronized history plus one entry the old release never sent.
  Future<void> seed(int count) => transaction(() async {
    await customStatement(
      '''
      WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n WHERE i + 1 < ?)
      INSERT INTO entries (id, vehicle, recorded_at, odometer_km, note, state)
      SELECT printf('seed-%06d', i),
             CASE i % 3 WHEN 0 THEN 'Avanza' WHEN 1 THEN 'XSR 155' ELSE 'Vario 160' END,
             1577836800000 + i * 14400000, 1000 + i * 7,
             CASE WHEN i % 100 = 0 THEN 'oil change ' || i END, 'accepted'
      FROM n''',
      [count],
    );
    await customStatement(
      "INSERT INTO entries VALUES ('v1-pending', 'Avanza', 1893456000000, 99999, "
      "'unsent before upgrade', 'pending')",
    );
  });
}

enum StoragePolicy {
  opfsOnly,

  /// For comparison only. See the storage failure tests.
  indexedDb,
  driftDefault,
}

class StorageUnavailable implements Exception {
  StorageUnavailable(this.available, this.missing);
  final Iterable<WasmStorageImplementation> available;
  final Iterable<MissingBrowserFeature> missing;

  @override
  String toString() =>
      'No durable SQLite storage. Available: ${available.map((e) => e.name).join(', ')}. '
      'Missing: ${missing.map((e) => e.name).join(', ')}.';
}

/// Opens SQLite on a backend that reports write failures through SQLite itself.
///
/// `WasmDatabase.open` would silently fall back to IndexedDB or memory, so the
/// prototype probes and chooses explicitly.
Future<(DatabaseConnection, WasmStorageImplementation)> openStorage(
  StoragePolicy policy,
) async {
  if (policy == StoragePolicy.driftDefault) {
    final result = await WasmDatabase.open(
      databaseName: databaseName,
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );
    return (result.resolvedExecutor, result.chosenImplementation);
  }
  final probe = await WasmDatabase.probe(
    sqlite3Uri: Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
    databaseName: databaseName,
  );
  final wanted = switch (policy) {
    StoragePolicy.opfsOnly => const [
      WasmStorageImplementation.opfsShared,
      WasmStorageImplementation.opfsLocks,
    ],
    _ => const [
      WasmStorageImplementation.sharedIndexedDb,
      WasmStorageImplementation.unsafeIndexedDb,
    ],
  };
  for (final storage in wanted) {
    if (probe.availableStorages.contains(storage)) {
      return (await probe.open(storage, databaseName), storage);
    }
  }
  throw StorageUnavailable(probe.availableStorages, probe.missingFeatures);
}
