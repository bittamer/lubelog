import 'package:drift/drift.dart';

import '../api/generated/analytics/models/meter_change.dart';
import '../l10n/units.dart';

part 'local_database.g.dart';

enum SyncStatus {
  /// Safe on this device. The server has not confirmed it yet.
  pending,

  /// Confirmed by a complete answer from the server.
  synced,

  /// The server refused it. It stays here until it is accepted or the owner decides otherwise.
  failed,
}

/// Records on this device: copies of what the server has, and those still waiting to get there.
/// [clientId] stays the same from the first save on, so sending a record twice adds nothing.
@TableIndex(name: 'local_records_timeline', columns: {#garageId, #occurredAt})
class LocalRecords extends Table {
  TextColumn get garageId => text()();
  TextColumn get clientId => text()();

  /// Null until the server has it, like [authorId] and [version].
  TextColumn get serverId => text().nullable()();
  TextColumn get vehicleId => text()();
  TextColumn get recordType => text()();
  IntColumn get occurredAt => integer().map(const _UtcMilliseconds())();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get totalAmount => text().nullable()();
  TextColumn get fuelJson => text().nullable()();
  TextColumn get chargingJson => text().nullable()();
  TextColumn get expenseJson => text().nullable()();
  TextColumn get noteJson => text().nullable()();
  TextColumn get currency => text().withDefault(const Constant(''))();
  TextColumn get maintenanceJson => text().nullable()();

  /// The reminders it completes. Before the server confirms the record, as this device expects it.
  TextColumn get completesJson => text().nullable()();
  TextColumn get authorId => text().nullable()();
  IntColumn get version => integer().nullable()();

  // Readings only. Exact decimals, as in the API.
  TextColumn get enteredValue => text().nullable()();
  TextColumn get enteredUnit => textEnum<DistanceUnit>().nullable()();
  TextColumn get odometerKm => text().nullable()();

  /// What happened to the odometer since the reading before, and where it stopped, in [enteredUnit].
  TextColumn get meterChange => textEnum<MeterChange>().withDefault(const Constant('none'))();
  TextColumn get meterEnd => text().nullable()();

  TextColumn get syncStatus => textEnum<SyncStatus>()();

  /// How often it was sent. Zero means the server cannot have it.
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  TextColumn get lastErrorFields => text().nullable()();
  IntColumn get createdLocalAt => integer().map(const _UtcMilliseconds())();

  @override
  Set<Column> get primaryKey => {garageId, clientId};
}

/// Photos and PDFs of this garage. Their bytes are files of their own in `FileStore`. [clientId] names
/// the attachment on the server too, and stays the same from the first save on.
@DataClassName('LocalAttachment')
class LocalAttachments extends Table {
  TextColumn get garageId => text()();
  TextColumn get clientId => text()();
  TextColumn get vehicleId => text()();

  /// Null for a document of the vehicle itself.
  TextColumn get recordClientId => text().nullable()();
  TextColumn get kind => text()();
  TextColumn get name => text()();
  IntColumn get size => integer()();

  /// The file on this device. Null when only the server has it. While [syncStatus] is not synced
  /// this is the only copy, and otherwise it can go whenever room is needed.
  TextColumn get file => text().nullable()();
  IntColumn get fileSize => integer().withDefault(const Constant(0))();
  IntColumn get usedAt => integer().map(const _UtcMilliseconds())();

  TextColumn get syncStatus => textEnum<SyncStatus>()();

  /// How often it was sent. Zero means the server cannot have it.
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer().map(const _UtcMilliseconds())();

  @override
  Set<Column> get primaryKey => {garageId, clientId};
}

/// Single values about this account on this device.
class LocalMeta extends Table {
  TextColumn get name => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {name};
}

/// A small copy of a vehicle's photo. Its version changes with the photo.
class LocalPhotos extends Table {
  TextColumn get vehicleId => text()();
  TextColumn get version => text()();
  BlobColumn get bytes => blob()();

  @override
  Set<Column> get primaryKey => {vehicleId};
}

class _UtcMilliseconds extends TypeConverter<DateTime, int> {
  const _UtcMilliseconds();

  @override
  DateTime fromSql(int fromDb) => DateTime.fromMillisecondsSinceEpoch(fromDb, isUtc: true);

  @override
  int toSql(DateTime value) => value.millisecondsSinceEpoch;
}

/// One account's database. After changing a table, raise [schemaVersion], write the migration inside
/// a transaction that also sets user_version, and run "dart run build_runner build".
@DriftDatabase(tables: [LocalRecords, LocalAttachments, LocalMeta, LocalPhotos])
class LocalDatabase extends _$LocalDatabase {
  LocalDatabase(super.executor);

  @override
  int get schemaVersion => 11;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    // Drift notes the version only after this. An app closed in between would find tables it thinks
    // it has yet to create, and could never open them again. Migrations need the same care.
    onCreate: (migrator) => transaction(() async {
      await migrator.createAll();
      await customStatement('PRAGMA user_version = $schemaVersion');
    }),
    onUpgrade: (migrator, from, to) => transaction(() async {
      if (from < 2) await migrator.createTable(localPhotos);
      if (from < 3) {
        await migrator.addColumn(localRecords, localRecords.meterChange);
        await migrator.addColumn(localRecords, localRecords.meterEnd);
      }
      if (from < 4) await migrator.createTable(localAttachments);
      if (from < 5) await migrator.addColumn(localRecords, localRecords.maintenanceJson);
      if (from < 6) await migrator.addColumn(localRecords, localRecords.expenseJson);
      if (from < 7) await migrator.addColumn(localRecords, localRecords.fuelJson);
      if (from < 8) await migrator.addColumn(localRecords, localRecords.chargingJson);
      if (from < 9) await migrator.addColumn(localRecords, localRecords.noteJson);
      if (from < 10) await migrator.addColumn(localRecords, localRecords.lastErrorFields);
      if (from < 11) await migrator.addColumn(localRecords, localRecords.completesJson);
      await customStatement('PRAGMA user_version = $to');
    }),
    // Drift's file system flushes the marker that retires a journal only at this level. Without it a
    // power cut could undo the last confirmed save.
    beforeOpen: (_) => customStatement('PRAGMA synchronous = EXTRA'),
  );
}
