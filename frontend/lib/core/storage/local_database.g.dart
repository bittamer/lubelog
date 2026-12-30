// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'local_database.dart';

// ignore_for_file: type=lint
class $LocalRecordsTable extends LocalRecords with TableInfo<$LocalRecordsTable, LocalRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _garageIdMeta = const VerificationMeta('garageId');
  @override
  late final GeneratedColumn<String> garageId = GeneratedColumn<String>(
    'garage_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta('clientId');
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'client_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverIdMeta = const VerificationMeta('serverId');
  @override
  late final GeneratedColumn<String> serverId = GeneratedColumn<String>(
    'server_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _vehicleIdMeta = const VerificationMeta('vehicleId');
  @override
  late final GeneratedColumn<String> vehicleId = GeneratedColumn<String>(
    'vehicle_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordTypeMeta = const VerificationMeta('recordType');
  @override
  late final GeneratedColumn<String> recordType = GeneratedColumn<String>(
    'record_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  ).withConverter<DateTime>($LocalRecordsTable.$converteroccurredAt);
  static const VerificationMeta _descriptionMeta = const VerificationMeta('description');
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _totalAmountMeta = const VerificationMeta('totalAmount');
  @override
  late final GeneratedColumn<String> totalAmount = GeneratedColumn<String>(
    'total_amount',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fuelJsonMeta = const VerificationMeta('fuelJson');
  @override
  late final GeneratedColumn<String> fuelJson = GeneratedColumn<String>(
    'fuel_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _chargingJsonMeta = const VerificationMeta('chargingJson');
  @override
  late final GeneratedColumn<String> chargingJson = GeneratedColumn<String>(
    'charging_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _expenseJsonMeta = const VerificationMeta('expenseJson');
  @override
  late final GeneratedColumn<String> expenseJson = GeneratedColumn<String>(
    'expense_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _noteJsonMeta = const VerificationMeta('noteJson');
  @override
  late final GeneratedColumn<String> noteJson = GeneratedColumn<String>(
    'note_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta('currency');
  @override
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _maintenanceJsonMeta = const VerificationMeta('maintenanceJson');
  @override
  late final GeneratedColumn<String> maintenanceJson = GeneratedColumn<String>(
    'maintenance_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _completesJsonMeta = const VerificationMeta('completesJson');
  @override
  late final GeneratedColumn<String> completesJson = GeneratedColumn<String>(
    'completes_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _authorIdMeta = const VerificationMeta('authorId');
  @override
  late final GeneratedColumn<String> authorId = GeneratedColumn<String>(
    'author_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta('version');
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _enteredValueMeta = const VerificationMeta('enteredValue');
  @override
  late final GeneratedColumn<String> enteredValue = GeneratedColumn<String>(
    'entered_value',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DistanceUnit?, String> enteredUnit = GeneratedColumn<String>(
    'entered_unit',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  ).withConverter<DistanceUnit?>($LocalRecordsTable.$converterenteredUnitn);
  static const VerificationMeta _odometerKmMeta = const VerificationMeta('odometerKm');
  @override
  late final GeneratedColumn<String> odometerKm = GeneratedColumn<String>(
    'odometer_km',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<MeterChange, String> meterChange = GeneratedColumn<String>(
    'meter_change',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('none'),
  ).withConverter<MeterChange>($LocalRecordsTable.$convertermeterChange);
  static const VerificationMeta _meterEndMeta = const VerificationMeta('meterEnd');
  @override
  late final GeneratedColumn<String> meterEnd = GeneratedColumn<String>(
    'meter_end',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<SyncStatus, String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  ).withConverter<SyncStatus>($LocalRecordsTable.$convertersyncStatus);
  static const VerificationMeta _attemptsMeta = const VerificationMeta('attempts');
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta('lastError');
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorFieldsMeta = const VerificationMeta('lastErrorFields');
  @override
  late final GeneratedColumn<String> lastErrorFields = GeneratedColumn<String>(
    'last_error_fields',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, int> createdLocalAt = GeneratedColumn<int>(
    'created_local_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  ).withConverter<DateTime>($LocalRecordsTable.$convertercreatedLocalAt);
  @override
  List<GeneratedColumn> get $columns => [
    garageId,
    clientId,
    serverId,
    vehicleId,
    recordType,
    occurredAt,
    description,
    notes,
    totalAmount,
    fuelJson,
    chargingJson,
    expenseJson,
    noteJson,
    currency,
    maintenanceJson,
    completesJson,
    authorId,
    version,
    enteredValue,
    enteredUnit,
    odometerKm,
    meterChange,
    meterEnd,
    syncStatus,
    attempts,
    lastError,
    lastErrorFields,
    createdLocalAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_records';
  @override
  VerificationContext validateIntegrity(Insertable<LocalRecord> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('garage_id')) {
      context.handle(_garageIdMeta, garageId.isAcceptableOrUnknown(data['garage_id']!, _garageIdMeta));
    } else if (isInserting) {
      context.missing(_garageIdMeta);
    }
    if (data.containsKey('client_id')) {
      context.handle(_clientIdMeta, clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta));
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('server_id')) {
      context.handle(_serverIdMeta, serverId.isAcceptableOrUnknown(data['server_id']!, _serverIdMeta));
    }
    if (data.containsKey('vehicle_id')) {
      context.handle(_vehicleIdMeta, vehicleId.isAcceptableOrUnknown(data['vehicle_id']!, _vehicleIdMeta));
    } else if (isInserting) {
      context.missing(_vehicleIdMeta);
    }
    if (data.containsKey('record_type')) {
      context.handle(_recordTypeMeta, recordType.isAcceptableOrUnknown(data['record_type']!, _recordTypeMeta));
    } else if (isInserting) {
      context.missing(_recordTypeMeta);
    }
    if (data.containsKey('description')) {
      context.handle(_descriptionMeta, description.isAcceptableOrUnknown(data['description']!, _descriptionMeta));
    }
    if (data.containsKey('notes')) {
      context.handle(_notesMeta, notes.isAcceptableOrUnknown(data['notes']!, _notesMeta));
    }
    if (data.containsKey('total_amount')) {
      context.handle(_totalAmountMeta, totalAmount.isAcceptableOrUnknown(data['total_amount']!, _totalAmountMeta));
    }
    if (data.containsKey('fuel_json')) {
      context.handle(_fuelJsonMeta, fuelJson.isAcceptableOrUnknown(data['fuel_json']!, _fuelJsonMeta));
    }
    if (data.containsKey('charging_json')) {
      context.handle(_chargingJsonMeta, chargingJson.isAcceptableOrUnknown(data['charging_json']!, _chargingJsonMeta));
    }
    if (data.containsKey('expense_json')) {
      context.handle(_expenseJsonMeta, expenseJson.isAcceptableOrUnknown(data['expense_json']!, _expenseJsonMeta));
    }
    if (data.containsKey('note_json')) {
      context.handle(_noteJsonMeta, noteJson.isAcceptableOrUnknown(data['note_json']!, _noteJsonMeta));
    }
    if (data.containsKey('currency')) {
      context.handle(_currencyMeta, currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta));
    }
    if (data.containsKey('maintenance_json')) {
      context.handle(
        _maintenanceJsonMeta,
        maintenanceJson.isAcceptableOrUnknown(data['maintenance_json']!, _maintenanceJsonMeta),
      );
    }
    if (data.containsKey('completes_json')) {
      context.handle(
        _completesJsonMeta,
        completesJson.isAcceptableOrUnknown(data['completes_json']!, _completesJsonMeta),
      );
    }
    if (data.containsKey('author_id')) {
      context.handle(_authorIdMeta, authorId.isAcceptableOrUnknown(data['author_id']!, _authorIdMeta));
    }
    if (data.containsKey('version')) {
      context.handle(_versionMeta, version.isAcceptableOrUnknown(data['version']!, _versionMeta));
    }
    if (data.containsKey('entered_value')) {
      context.handle(_enteredValueMeta, enteredValue.isAcceptableOrUnknown(data['entered_value']!, _enteredValueMeta));
    }
    if (data.containsKey('odometer_km')) {
      context.handle(_odometerKmMeta, odometerKm.isAcceptableOrUnknown(data['odometer_km']!, _odometerKmMeta));
    }
    if (data.containsKey('meter_end')) {
      context.handle(_meterEndMeta, meterEnd.isAcceptableOrUnknown(data['meter_end']!, _meterEndMeta));
    }
    if (data.containsKey('attempts')) {
      context.handle(_attemptsMeta, attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta));
    }
    if (data.containsKey('last_error')) {
      context.handle(_lastErrorMeta, lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta));
    }
    if (data.containsKey('last_error_fields')) {
      context.handle(
        _lastErrorFieldsMeta,
        lastErrorFields.isAcceptableOrUnknown(data['last_error_fields']!, _lastErrorFieldsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {garageId, clientId};
  @override
  LocalRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalRecord(
      garageId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}garage_id'])!,
      clientId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}client_id'])!,
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id']),
      vehicleId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}vehicle_id'])!,
      recordType: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}record_type'])!,
      occurredAt: $LocalRecordsTable.$converteroccurredAt.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}occurred_at'])!,
      ),
      description: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}description'])!,
      notes: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}notes'])!,
      totalAmount: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}total_amount']),
      fuelJson: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}fuel_json']),
      chargingJson: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}charging_json']),
      expenseJson: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}expense_json']),
      noteJson: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}note_json']),
      currency: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}currency'])!,
      maintenanceJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}maintenance_json'],
      ),
      completesJson: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}completes_json']),
      authorId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}author_id']),
      version: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}version']),
      enteredValue: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}entered_value']),
      enteredUnit: $LocalRecordsTable.$converterenteredUnitn.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}entered_unit']),
      ),
      odometerKm: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}odometer_km']),
      meterChange: $LocalRecordsTable.$convertermeterChange.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}meter_change'])!,
      ),
      meterEnd: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}meter_end']),
      syncStatus: $LocalRecordsTable.$convertersyncStatus.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      ),
      attempts: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}attempts'])!,
      lastError: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}last_error']),
      lastErrorFields: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error_fields'],
      ),
      createdLocalAt: $LocalRecordsTable.$convertercreatedLocalAt.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}created_local_at'])!,
      ),
    );
  }

  @override
  $LocalRecordsTable createAlias(String alias) {
    return $LocalRecordsTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, int> $converteroccurredAt = const _UtcMilliseconds();
  static JsonTypeConverter2<DistanceUnit, String, String> $converterenteredUnit = const EnumNameConverter<DistanceUnit>(
    DistanceUnit.values,
  );
  static JsonTypeConverter2<DistanceUnit?, String?, String?> $converterenteredUnitn = JsonTypeConverter2.asNullable(
    $converterenteredUnit,
  );
  static JsonTypeConverter2<MeterChange, String, String> $convertermeterChange = const EnumNameConverter<MeterChange>(
    MeterChange.values,
  );
  static JsonTypeConverter2<SyncStatus, String, String> $convertersyncStatus = const EnumNameConverter<SyncStatus>(
    SyncStatus.values,
  );
  static TypeConverter<DateTime, int> $convertercreatedLocalAt = const _UtcMilliseconds();
}

class LocalRecord extends DataClass implements Insertable<LocalRecord> {
  final String garageId;
  final String clientId;

  /// Null until the server has it, like [authorId] and [version].
  final String? serverId;
  final String vehicleId;
  final String recordType;
  final DateTime occurredAt;
  final String description;
  final String notes;
  final String? totalAmount;
  final String? fuelJson;
  final String? chargingJson;
  final String? expenseJson;
  final String? noteJson;
  final String currency;
  final String? maintenanceJson;

  /// The reminders it completes. Before the server confirms the record, as this device expects it.
  final String? completesJson;
  final String? authorId;
  final int? version;
  final String? enteredValue;
  final DistanceUnit? enteredUnit;
  final String? odometerKm;

  /// What happened to the odometer since the reading before, and where it stopped, in [enteredUnit].
  final MeterChange meterChange;
  final String? meterEnd;
  final SyncStatus syncStatus;

  /// How often it was sent. Zero means the server cannot have it.
  final int attempts;
  final String? lastError;
  final String? lastErrorFields;
  final DateTime createdLocalAt;
  const LocalRecord({
    required this.garageId,
    required this.clientId,
    this.serverId,
    required this.vehicleId,
    required this.recordType,
    required this.occurredAt,
    required this.description,
    required this.notes,
    this.totalAmount,
    this.fuelJson,
    this.chargingJson,
    this.expenseJson,
    this.noteJson,
    required this.currency,
    this.maintenanceJson,
    this.completesJson,
    this.authorId,
    this.version,
    this.enteredValue,
    this.enteredUnit,
    this.odometerKm,
    required this.meterChange,
    this.meterEnd,
    required this.syncStatus,
    required this.attempts,
    this.lastError,
    this.lastErrorFields,
    required this.createdLocalAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['garage_id'] = Variable<String>(garageId);
    map['client_id'] = Variable<String>(clientId);
    if (!nullToAbsent || serverId != null) {
      map['server_id'] = Variable<String>(serverId);
    }
    map['vehicle_id'] = Variable<String>(vehicleId);
    map['record_type'] = Variable<String>(recordType);
    {
      map['occurred_at'] = Variable<int>($LocalRecordsTable.$converteroccurredAt.toSql(occurredAt));
    }
    map['description'] = Variable<String>(description);
    map['notes'] = Variable<String>(notes);
    if (!nullToAbsent || totalAmount != null) {
      map['total_amount'] = Variable<String>(totalAmount);
    }
    if (!nullToAbsent || fuelJson != null) {
      map['fuel_json'] = Variable<String>(fuelJson);
    }
    if (!nullToAbsent || chargingJson != null) {
      map['charging_json'] = Variable<String>(chargingJson);
    }
    if (!nullToAbsent || expenseJson != null) {
      map['expense_json'] = Variable<String>(expenseJson);
    }
    if (!nullToAbsent || noteJson != null) {
      map['note_json'] = Variable<String>(noteJson);
    }
    map['currency'] = Variable<String>(currency);
    if (!nullToAbsent || maintenanceJson != null) {
      map['maintenance_json'] = Variable<String>(maintenanceJson);
    }
    if (!nullToAbsent || completesJson != null) {
      map['completes_json'] = Variable<String>(completesJson);
    }
    if (!nullToAbsent || authorId != null) {
      map['author_id'] = Variable<String>(authorId);
    }
    if (!nullToAbsent || version != null) {
      map['version'] = Variable<int>(version);
    }
    if (!nullToAbsent || enteredValue != null) {
      map['entered_value'] = Variable<String>(enteredValue);
    }
    if (!nullToAbsent || enteredUnit != null) {
      map['entered_unit'] = Variable<String>($LocalRecordsTable.$converterenteredUnitn.toSql(enteredUnit));
    }
    if (!nullToAbsent || odometerKm != null) {
      map['odometer_km'] = Variable<String>(odometerKm);
    }
    {
      map['meter_change'] = Variable<String>($LocalRecordsTable.$convertermeterChange.toSql(meterChange));
    }
    if (!nullToAbsent || meterEnd != null) {
      map['meter_end'] = Variable<String>(meterEnd);
    }
    {
      map['sync_status'] = Variable<String>($LocalRecordsTable.$convertersyncStatus.toSql(syncStatus));
    }
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    if (!nullToAbsent || lastErrorFields != null) {
      map['last_error_fields'] = Variable<String>(lastErrorFields);
    }
    {
      map['created_local_at'] = Variable<int>($LocalRecordsTable.$convertercreatedLocalAt.toSql(createdLocalAt));
    }
    return map;
  }

  LocalRecordsCompanion toCompanion(bool nullToAbsent) {
    return LocalRecordsCompanion(
      garageId: Value(garageId),
      clientId: Value(clientId),
      serverId: serverId == null && nullToAbsent ? const Value.absent() : Value(serverId),
      vehicleId: Value(vehicleId),
      recordType: Value(recordType),
      occurredAt: Value(occurredAt),
      description: Value(description),
      notes: Value(notes),
      totalAmount: totalAmount == null && nullToAbsent ? const Value.absent() : Value(totalAmount),
      fuelJson: fuelJson == null && nullToAbsent ? const Value.absent() : Value(fuelJson),
      chargingJson: chargingJson == null && nullToAbsent ? const Value.absent() : Value(chargingJson),
      expenseJson: expenseJson == null && nullToAbsent ? const Value.absent() : Value(expenseJson),
      noteJson: noteJson == null && nullToAbsent ? const Value.absent() : Value(noteJson),
      currency: Value(currency),
      maintenanceJson: maintenanceJson == null && nullToAbsent ? const Value.absent() : Value(maintenanceJson),
      completesJson: completesJson == null && nullToAbsent ? const Value.absent() : Value(completesJson),
      authorId: authorId == null && nullToAbsent ? const Value.absent() : Value(authorId),
      version: version == null && nullToAbsent ? const Value.absent() : Value(version),
      enteredValue: enteredValue == null && nullToAbsent ? const Value.absent() : Value(enteredValue),
      enteredUnit: enteredUnit == null && nullToAbsent ? const Value.absent() : Value(enteredUnit),
      odometerKm: odometerKm == null && nullToAbsent ? const Value.absent() : Value(odometerKm),
      meterChange: Value(meterChange),
      meterEnd: meterEnd == null && nullToAbsent ? const Value.absent() : Value(meterEnd),
      syncStatus: Value(syncStatus),
      attempts: Value(attempts),
      lastError: lastError == null && nullToAbsent ? const Value.absent() : Value(lastError),
      lastErrorFields: lastErrorFields == null && nullToAbsent ? const Value.absent() : Value(lastErrorFields),
      createdLocalAt: Value(createdLocalAt),
    );
  }

  factory LocalRecord.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalRecord(
      garageId: serializer.fromJson<String>(json['garageId']),
      clientId: serializer.fromJson<String>(json['clientId']),
      serverId: serializer.fromJson<String?>(json['serverId']),
      vehicleId: serializer.fromJson<String>(json['vehicleId']),
      recordType: serializer.fromJson<String>(json['recordType']),
      occurredAt: serializer.fromJson<DateTime>(json['occurredAt']),
      description: serializer.fromJson<String>(json['description']),
      notes: serializer.fromJson<String>(json['notes']),
      totalAmount: serializer.fromJson<String?>(json['totalAmount']),
      fuelJson: serializer.fromJson<String?>(json['fuelJson']),
      chargingJson: serializer.fromJson<String?>(json['chargingJson']),
      expenseJson: serializer.fromJson<String?>(json['expenseJson']),
      noteJson: serializer.fromJson<String?>(json['noteJson']),
      currency: serializer.fromJson<String>(json['currency']),
      maintenanceJson: serializer.fromJson<String?>(json['maintenanceJson']),
      completesJson: serializer.fromJson<String?>(json['completesJson']),
      authorId: serializer.fromJson<String?>(json['authorId']),
      version: serializer.fromJson<int?>(json['version']),
      enteredValue: serializer.fromJson<String?>(json['enteredValue']),
      enteredUnit: $LocalRecordsTable.$converterenteredUnitn.fromJson(
        serializer.fromJson<String?>(json['enteredUnit']),
      ),
      odometerKm: serializer.fromJson<String?>(json['odometerKm']),
      meterChange: $LocalRecordsTable.$convertermeterChange.fromJson(serializer.fromJson<String>(json['meterChange'])),
      meterEnd: serializer.fromJson<String?>(json['meterEnd']),
      syncStatus: $LocalRecordsTable.$convertersyncStatus.fromJson(serializer.fromJson<String>(json['syncStatus'])),
      attempts: serializer.fromJson<int>(json['attempts']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      lastErrorFields: serializer.fromJson<String?>(json['lastErrorFields']),
      createdLocalAt: serializer.fromJson<DateTime>(json['createdLocalAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'garageId': serializer.toJson<String>(garageId),
      'clientId': serializer.toJson<String>(clientId),
      'serverId': serializer.toJson<String?>(serverId),
      'vehicleId': serializer.toJson<String>(vehicleId),
      'recordType': serializer.toJson<String>(recordType),
      'occurredAt': serializer.toJson<DateTime>(occurredAt),
      'description': serializer.toJson<String>(description),
      'notes': serializer.toJson<String>(notes),
      'totalAmount': serializer.toJson<String?>(totalAmount),
      'fuelJson': serializer.toJson<String?>(fuelJson),
      'chargingJson': serializer.toJson<String?>(chargingJson),
      'expenseJson': serializer.toJson<String?>(expenseJson),
      'noteJson': serializer.toJson<String?>(noteJson),
      'currency': serializer.toJson<String>(currency),
      'maintenanceJson': serializer.toJson<String?>(maintenanceJson),
      'completesJson': serializer.toJson<String?>(completesJson),
      'authorId': serializer.toJson<String?>(authorId),
      'version': serializer.toJson<int?>(version),
      'enteredValue': serializer.toJson<String?>(enteredValue),
      'enteredUnit': serializer.toJson<String?>($LocalRecordsTable.$converterenteredUnitn.toJson(enteredUnit)),
      'odometerKm': serializer.toJson<String?>(odometerKm),
      'meterChange': serializer.toJson<String>($LocalRecordsTable.$convertermeterChange.toJson(meterChange)),
      'meterEnd': serializer.toJson<String?>(meterEnd),
      'syncStatus': serializer.toJson<String>($LocalRecordsTable.$convertersyncStatus.toJson(syncStatus)),
      'attempts': serializer.toJson<int>(attempts),
      'lastError': serializer.toJson<String?>(lastError),
      'lastErrorFields': serializer.toJson<String?>(lastErrorFields),
      'createdLocalAt': serializer.toJson<DateTime>(createdLocalAt),
    };
  }

  LocalRecord copyWith({
    String? garageId,
    String? clientId,
    Value<String?> serverId = const Value.absent(),
    String? vehicleId,
    String? recordType,
    DateTime? occurredAt,
    String? description,
    String? notes,
    Value<String?> totalAmount = const Value.absent(),
    Value<String?> fuelJson = const Value.absent(),
    Value<String?> chargingJson = const Value.absent(),
    Value<String?> expenseJson = const Value.absent(),
    Value<String?> noteJson = const Value.absent(),
    String? currency,
    Value<String?> maintenanceJson = const Value.absent(),
    Value<String?> completesJson = const Value.absent(),
    Value<String?> authorId = const Value.absent(),
    Value<int?> version = const Value.absent(),
    Value<String?> enteredValue = const Value.absent(),
    Value<DistanceUnit?> enteredUnit = const Value.absent(),
    Value<String?> odometerKm = const Value.absent(),
    MeterChange? meterChange,
    Value<String?> meterEnd = const Value.absent(),
    SyncStatus? syncStatus,
    int? attempts,
    Value<String?> lastError = const Value.absent(),
    Value<String?> lastErrorFields = const Value.absent(),
    DateTime? createdLocalAt,
  }) => LocalRecord(
    garageId: garageId ?? this.garageId,
    clientId: clientId ?? this.clientId,
    serverId: serverId.present ? serverId.value : this.serverId,
    vehicleId: vehicleId ?? this.vehicleId,
    recordType: recordType ?? this.recordType,
    occurredAt: occurredAt ?? this.occurredAt,
    description: description ?? this.description,
    notes: notes ?? this.notes,
    totalAmount: totalAmount.present ? totalAmount.value : this.totalAmount,
    fuelJson: fuelJson.present ? fuelJson.value : this.fuelJson,
    chargingJson: chargingJson.present ? chargingJson.value : this.chargingJson,
    expenseJson: expenseJson.present ? expenseJson.value : this.expenseJson,
    noteJson: noteJson.present ? noteJson.value : this.noteJson,
    currency: currency ?? this.currency,
    maintenanceJson: maintenanceJson.present ? maintenanceJson.value : this.maintenanceJson,
    completesJson: completesJson.present ? completesJson.value : this.completesJson,
    authorId: authorId.present ? authorId.value : this.authorId,
    version: version.present ? version.value : this.version,
    enteredValue: enteredValue.present ? enteredValue.value : this.enteredValue,
    enteredUnit: enteredUnit.present ? enteredUnit.value : this.enteredUnit,
    odometerKm: odometerKm.present ? odometerKm.value : this.odometerKm,
    meterChange: meterChange ?? this.meterChange,
    meterEnd: meterEnd.present ? meterEnd.value : this.meterEnd,
    syncStatus: syncStatus ?? this.syncStatus,
    attempts: attempts ?? this.attempts,
    lastError: lastError.present ? lastError.value : this.lastError,
    lastErrorFields: lastErrorFields.present ? lastErrorFields.value : this.lastErrorFields,
    createdLocalAt: createdLocalAt ?? this.createdLocalAt,
  );
  LocalRecord copyWithCompanion(LocalRecordsCompanion data) {
    return LocalRecord(
      garageId: data.garageId.present ? data.garageId.value : this.garageId,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      vehicleId: data.vehicleId.present ? data.vehicleId.value : this.vehicleId,
      recordType: data.recordType.present ? data.recordType.value : this.recordType,
      occurredAt: data.occurredAt.present ? data.occurredAt.value : this.occurredAt,
      description: data.description.present ? data.description.value : this.description,
      notes: data.notes.present ? data.notes.value : this.notes,
      totalAmount: data.totalAmount.present ? data.totalAmount.value : this.totalAmount,
      fuelJson: data.fuelJson.present ? data.fuelJson.value : this.fuelJson,
      chargingJson: data.chargingJson.present ? data.chargingJson.value : this.chargingJson,
      expenseJson: data.expenseJson.present ? data.expenseJson.value : this.expenseJson,
      noteJson: data.noteJson.present ? data.noteJson.value : this.noteJson,
      currency: data.currency.present ? data.currency.value : this.currency,
      maintenanceJson: data.maintenanceJson.present ? data.maintenanceJson.value : this.maintenanceJson,
      completesJson: data.completesJson.present ? data.completesJson.value : this.completesJson,
      authorId: data.authorId.present ? data.authorId.value : this.authorId,
      version: data.version.present ? data.version.value : this.version,
      enteredValue: data.enteredValue.present ? data.enteredValue.value : this.enteredValue,
      enteredUnit: data.enteredUnit.present ? data.enteredUnit.value : this.enteredUnit,
      odometerKm: data.odometerKm.present ? data.odometerKm.value : this.odometerKm,
      meterChange: data.meterChange.present ? data.meterChange.value : this.meterChange,
      meterEnd: data.meterEnd.present ? data.meterEnd.value : this.meterEnd,
      syncStatus: data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      lastErrorFields: data.lastErrorFields.present ? data.lastErrorFields.value : this.lastErrorFields,
      createdLocalAt: data.createdLocalAt.present ? data.createdLocalAt.value : this.createdLocalAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalRecord(')
          ..write('garageId: $garageId, ')
          ..write('clientId: $clientId, ')
          ..write('serverId: $serverId, ')
          ..write('vehicleId: $vehicleId, ')
          ..write('recordType: $recordType, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('description: $description, ')
          ..write('notes: $notes, ')
          ..write('totalAmount: $totalAmount, ')
          ..write('fuelJson: $fuelJson, ')
          ..write('chargingJson: $chargingJson, ')
          ..write('expenseJson: $expenseJson, ')
          ..write('noteJson: $noteJson, ')
          ..write('currency: $currency, ')
          ..write('maintenanceJson: $maintenanceJson, ')
          ..write('completesJson: $completesJson, ')
          ..write('authorId: $authorId, ')
          ..write('version: $version, ')
          ..write('enteredValue: $enteredValue, ')
          ..write('enteredUnit: $enteredUnit, ')
          ..write('odometerKm: $odometerKm, ')
          ..write('meterChange: $meterChange, ')
          ..write('meterEnd: $meterEnd, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError, ')
          ..write('lastErrorFields: $lastErrorFields, ')
          ..write('createdLocalAt: $createdLocalAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    garageId,
    clientId,
    serverId,
    vehicleId,
    recordType,
    occurredAt,
    description,
    notes,
    totalAmount,
    fuelJson,
    chargingJson,
    expenseJson,
    noteJson,
    currency,
    maintenanceJson,
    completesJson,
    authorId,
    version,
    enteredValue,
    enteredUnit,
    odometerKm,
    meterChange,
    meterEnd,
    syncStatus,
    attempts,
    lastError,
    lastErrorFields,
    createdLocalAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalRecord &&
          other.garageId == this.garageId &&
          other.clientId == this.clientId &&
          other.serverId == this.serverId &&
          other.vehicleId == this.vehicleId &&
          other.recordType == this.recordType &&
          other.occurredAt == this.occurredAt &&
          other.description == this.description &&
          other.notes == this.notes &&
          other.totalAmount == this.totalAmount &&
          other.fuelJson == this.fuelJson &&
          other.chargingJson == this.chargingJson &&
          other.expenseJson == this.expenseJson &&
          other.noteJson == this.noteJson &&
          other.currency == this.currency &&
          other.maintenanceJson == this.maintenanceJson &&
          other.completesJson == this.completesJson &&
          other.authorId == this.authorId &&
          other.version == this.version &&
          other.enteredValue == this.enteredValue &&
          other.enteredUnit == this.enteredUnit &&
          other.odometerKm == this.odometerKm &&
          other.meterChange == this.meterChange &&
          other.meterEnd == this.meterEnd &&
          other.syncStatus == this.syncStatus &&
          other.attempts == this.attempts &&
          other.lastError == this.lastError &&
          other.lastErrorFields == this.lastErrorFields &&
          other.createdLocalAt == this.createdLocalAt);
}

class LocalRecordsCompanion extends UpdateCompanion<LocalRecord> {
  final Value<String> garageId;
  final Value<String> clientId;
  final Value<String?> serverId;
  final Value<String> vehicleId;
  final Value<String> recordType;
  final Value<DateTime> occurredAt;
  final Value<String> description;
  final Value<String> notes;
  final Value<String?> totalAmount;
  final Value<String?> fuelJson;
  final Value<String?> chargingJson;
  final Value<String?> expenseJson;
  final Value<String?> noteJson;
  final Value<String> currency;
  final Value<String?> maintenanceJson;
  final Value<String?> completesJson;
  final Value<String?> authorId;
  final Value<int?> version;
  final Value<String?> enteredValue;
  final Value<DistanceUnit?> enteredUnit;
  final Value<String?> odometerKm;
  final Value<MeterChange> meterChange;
  final Value<String?> meterEnd;
  final Value<SyncStatus> syncStatus;
  final Value<int> attempts;
  final Value<String?> lastError;
  final Value<String?> lastErrorFields;
  final Value<DateTime> createdLocalAt;
  final Value<int> rowid;
  const LocalRecordsCompanion({
    this.garageId = const Value.absent(),
    this.clientId = const Value.absent(),
    this.serverId = const Value.absent(),
    this.vehicleId = const Value.absent(),
    this.recordType = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.description = const Value.absent(),
    this.notes = const Value.absent(),
    this.totalAmount = const Value.absent(),
    this.fuelJson = const Value.absent(),
    this.chargingJson = const Value.absent(),
    this.expenseJson = const Value.absent(),
    this.noteJson = const Value.absent(),
    this.currency = const Value.absent(),
    this.maintenanceJson = const Value.absent(),
    this.completesJson = const Value.absent(),
    this.authorId = const Value.absent(),
    this.version = const Value.absent(),
    this.enteredValue = const Value.absent(),
    this.enteredUnit = const Value.absent(),
    this.odometerKm = const Value.absent(),
    this.meterChange = const Value.absent(),
    this.meterEnd = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
    this.lastErrorFields = const Value.absent(),
    this.createdLocalAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalRecordsCompanion.insert({
    required String garageId,
    required String clientId,
    this.serverId = const Value.absent(),
    required String vehicleId,
    required String recordType,
    required DateTime occurredAt,
    this.description = const Value.absent(),
    this.notes = const Value.absent(),
    this.totalAmount = const Value.absent(),
    this.fuelJson = const Value.absent(),
    this.chargingJson = const Value.absent(),
    this.expenseJson = const Value.absent(),
    this.noteJson = const Value.absent(),
    this.currency = const Value.absent(),
    this.maintenanceJson = const Value.absent(),
    this.completesJson = const Value.absent(),
    this.authorId = const Value.absent(),
    this.version = const Value.absent(),
    this.enteredValue = const Value.absent(),
    this.enteredUnit = const Value.absent(),
    this.odometerKm = const Value.absent(),
    this.meterChange = const Value.absent(),
    this.meterEnd = const Value.absent(),
    required SyncStatus syncStatus,
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
    this.lastErrorFields = const Value.absent(),
    required DateTime createdLocalAt,
    this.rowid = const Value.absent(),
  }) : garageId = Value(garageId),
       clientId = Value(clientId),
       vehicleId = Value(vehicleId),
       recordType = Value(recordType),
       occurredAt = Value(occurredAt),
       syncStatus = Value(syncStatus),
       createdLocalAt = Value(createdLocalAt);
  static Insertable<LocalRecord> custom({
    Expression<String>? garageId,
    Expression<String>? clientId,
    Expression<String>? serverId,
    Expression<String>? vehicleId,
    Expression<String>? recordType,
    Expression<int>? occurredAt,
    Expression<String>? description,
    Expression<String>? notes,
    Expression<String>? totalAmount,
    Expression<String>? fuelJson,
    Expression<String>? chargingJson,
    Expression<String>? expenseJson,
    Expression<String>? noteJson,
    Expression<String>? currency,
    Expression<String>? maintenanceJson,
    Expression<String>? completesJson,
    Expression<String>? authorId,
    Expression<int>? version,
    Expression<String>? enteredValue,
    Expression<String>? enteredUnit,
    Expression<String>? odometerKm,
    Expression<String>? meterChange,
    Expression<String>? meterEnd,
    Expression<String>? syncStatus,
    Expression<int>? attempts,
    Expression<String>? lastError,
    Expression<String>? lastErrorFields,
    Expression<int>? createdLocalAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (garageId != null) 'garage_id': garageId,
      if (clientId != null) 'client_id': clientId,
      if (serverId != null) 'server_id': serverId,
      if (vehicleId != null) 'vehicle_id': vehicleId,
      if (recordType != null) 'record_type': recordType,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (description != null) 'description': description,
      if (notes != null) 'notes': notes,
      if (totalAmount != null) 'total_amount': totalAmount,
      if (fuelJson != null) 'fuel_json': fuelJson,
      if (chargingJson != null) 'charging_json': chargingJson,
      if (expenseJson != null) 'expense_json': expenseJson,
      if (noteJson != null) 'note_json': noteJson,
      if (currency != null) 'currency': currency,
      if (maintenanceJson != null) 'maintenance_json': maintenanceJson,
      if (completesJson != null) 'completes_json': completesJson,
      if (authorId != null) 'author_id': authorId,
      if (version != null) 'version': version,
      if (enteredValue != null) 'entered_value': enteredValue,
      if (enteredUnit != null) 'entered_unit': enteredUnit,
      if (odometerKm != null) 'odometer_km': odometerKm,
      if (meterChange != null) 'meter_change': meterChange,
      if (meterEnd != null) 'meter_end': meterEnd,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (attempts != null) 'attempts': attempts,
      if (lastError != null) 'last_error': lastError,
      if (lastErrorFields != null) 'last_error_fields': lastErrorFields,
      if (createdLocalAt != null) 'created_local_at': createdLocalAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalRecordsCompanion copyWith({
    Value<String>? garageId,
    Value<String>? clientId,
    Value<String?>? serverId,
    Value<String>? vehicleId,
    Value<String>? recordType,
    Value<DateTime>? occurredAt,
    Value<String>? description,
    Value<String>? notes,
    Value<String?>? totalAmount,
    Value<String?>? fuelJson,
    Value<String?>? chargingJson,
    Value<String?>? expenseJson,
    Value<String?>? noteJson,
    Value<String>? currency,
    Value<String?>? maintenanceJson,
    Value<String?>? completesJson,
    Value<String?>? authorId,
    Value<int?>? version,
    Value<String?>? enteredValue,
    Value<DistanceUnit?>? enteredUnit,
    Value<String?>? odometerKm,
    Value<MeterChange>? meterChange,
    Value<String?>? meterEnd,
    Value<SyncStatus>? syncStatus,
    Value<int>? attempts,
    Value<String?>? lastError,
    Value<String?>? lastErrorFields,
    Value<DateTime>? createdLocalAt,
    Value<int>? rowid,
  }) {
    return LocalRecordsCompanion(
      garageId: garageId ?? this.garageId,
      clientId: clientId ?? this.clientId,
      serverId: serverId ?? this.serverId,
      vehicleId: vehicleId ?? this.vehicleId,
      recordType: recordType ?? this.recordType,
      occurredAt: occurredAt ?? this.occurredAt,
      description: description ?? this.description,
      notes: notes ?? this.notes,
      totalAmount: totalAmount ?? this.totalAmount,
      fuelJson: fuelJson ?? this.fuelJson,
      chargingJson: chargingJson ?? this.chargingJson,
      expenseJson: expenseJson ?? this.expenseJson,
      noteJson: noteJson ?? this.noteJson,
      currency: currency ?? this.currency,
      maintenanceJson: maintenanceJson ?? this.maintenanceJson,
      completesJson: completesJson ?? this.completesJson,
      authorId: authorId ?? this.authorId,
      version: version ?? this.version,
      enteredValue: enteredValue ?? this.enteredValue,
      enteredUnit: enteredUnit ?? this.enteredUnit,
      odometerKm: odometerKm ?? this.odometerKm,
      meterChange: meterChange ?? this.meterChange,
      meterEnd: meterEnd ?? this.meterEnd,
      syncStatus: syncStatus ?? this.syncStatus,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
      lastErrorFields: lastErrorFields ?? this.lastErrorFields,
      createdLocalAt: createdLocalAt ?? this.createdLocalAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (garageId.present) {
      map['garage_id'] = Variable<String>(garageId.value);
    }
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (serverId.present) {
      map['server_id'] = Variable<String>(serverId.value);
    }
    if (vehicleId.present) {
      map['vehicle_id'] = Variable<String>(vehicleId.value);
    }
    if (recordType.present) {
      map['record_type'] = Variable<String>(recordType.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>($LocalRecordsTable.$converteroccurredAt.toSql(occurredAt.value));
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (totalAmount.present) {
      map['total_amount'] = Variable<String>(totalAmount.value);
    }
    if (fuelJson.present) {
      map['fuel_json'] = Variable<String>(fuelJson.value);
    }
    if (chargingJson.present) {
      map['charging_json'] = Variable<String>(chargingJson.value);
    }
    if (expenseJson.present) {
      map['expense_json'] = Variable<String>(expenseJson.value);
    }
    if (noteJson.present) {
      map['note_json'] = Variable<String>(noteJson.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (maintenanceJson.present) {
      map['maintenance_json'] = Variable<String>(maintenanceJson.value);
    }
    if (completesJson.present) {
      map['completes_json'] = Variable<String>(completesJson.value);
    }
    if (authorId.present) {
      map['author_id'] = Variable<String>(authorId.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (enteredValue.present) {
      map['entered_value'] = Variable<String>(enteredValue.value);
    }
    if (enteredUnit.present) {
      map['entered_unit'] = Variable<String>($LocalRecordsTable.$converterenteredUnitn.toSql(enteredUnit.value));
    }
    if (odometerKm.present) {
      map['odometer_km'] = Variable<String>(odometerKm.value);
    }
    if (meterChange.present) {
      map['meter_change'] = Variable<String>($LocalRecordsTable.$convertermeterChange.toSql(meterChange.value));
    }
    if (meterEnd.present) {
      map['meter_end'] = Variable<String>(meterEnd.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>($LocalRecordsTable.$convertersyncStatus.toSql(syncStatus.value));
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (lastErrorFields.present) {
      map['last_error_fields'] = Variable<String>(lastErrorFields.value);
    }
    if (createdLocalAt.present) {
      map['created_local_at'] = Variable<int>($LocalRecordsTable.$convertercreatedLocalAt.toSql(createdLocalAt.value));
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalRecordsCompanion(')
          ..write('garageId: $garageId, ')
          ..write('clientId: $clientId, ')
          ..write('serverId: $serverId, ')
          ..write('vehicleId: $vehicleId, ')
          ..write('recordType: $recordType, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('description: $description, ')
          ..write('notes: $notes, ')
          ..write('totalAmount: $totalAmount, ')
          ..write('fuelJson: $fuelJson, ')
          ..write('chargingJson: $chargingJson, ')
          ..write('expenseJson: $expenseJson, ')
          ..write('noteJson: $noteJson, ')
          ..write('currency: $currency, ')
          ..write('maintenanceJson: $maintenanceJson, ')
          ..write('completesJson: $completesJson, ')
          ..write('authorId: $authorId, ')
          ..write('version: $version, ')
          ..write('enteredValue: $enteredValue, ')
          ..write('enteredUnit: $enteredUnit, ')
          ..write('odometerKm: $odometerKm, ')
          ..write('meterChange: $meterChange, ')
          ..write('meterEnd: $meterEnd, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError, ')
          ..write('lastErrorFields: $lastErrorFields, ')
          ..write('createdLocalAt: $createdLocalAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalAttachmentsTable extends LocalAttachments with TableInfo<$LocalAttachmentsTable, LocalAttachment> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalAttachmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _garageIdMeta = const VerificationMeta('garageId');
  @override
  late final GeneratedColumn<String> garageId = GeneratedColumn<String>(
    'garage_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta('clientId');
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'client_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _vehicleIdMeta = const VerificationMeta('vehicleId');
  @override
  late final GeneratedColumn<String> vehicleId = GeneratedColumn<String>(
    'vehicle_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordClientIdMeta = const VerificationMeta('recordClientId');
  @override
  late final GeneratedColumn<String> recordClientId = GeneratedColumn<String>(
    'record_client_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileMeta = const VerificationMeta('file');
  @override
  late final GeneratedColumn<String> file = GeneratedColumn<String>(
    'file',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta('fileSize');
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, int> usedAt = GeneratedColumn<int>(
    'used_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  ).withConverter<DateTime>($LocalAttachmentsTable.$converterusedAt);
  @override
  late final GeneratedColumnWithTypeConverter<SyncStatus, String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  ).withConverter<SyncStatus>($LocalAttachmentsTable.$convertersyncStatus);
  static const VerificationMeta _attemptsMeta = const VerificationMeta('attempts');
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta('lastError');
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  ).withConverter<DateTime>($LocalAttachmentsTable.$convertercreatedAt);
  @override
  List<GeneratedColumn> get $columns => [
    garageId,
    clientId,
    vehicleId,
    recordClientId,
    kind,
    name,
    size,
    file,
    fileSize,
    usedAt,
    syncStatus,
    attempts,
    lastError,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_attachments';
  @override
  VerificationContext validateIntegrity(Insertable<LocalAttachment> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('garage_id')) {
      context.handle(_garageIdMeta, garageId.isAcceptableOrUnknown(data['garage_id']!, _garageIdMeta));
    } else if (isInserting) {
      context.missing(_garageIdMeta);
    }
    if (data.containsKey('client_id')) {
      context.handle(_clientIdMeta, clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta));
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('vehicle_id')) {
      context.handle(_vehicleIdMeta, vehicleId.isAcceptableOrUnknown(data['vehicle_id']!, _vehicleIdMeta));
    } else if (isInserting) {
      context.missing(_vehicleIdMeta);
    }
    if (data.containsKey('record_client_id')) {
      context.handle(
        _recordClientIdMeta,
        recordClientId.isAcceptableOrUnknown(data['record_client_id']!, _recordClientIdMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(_kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('name')) {
      context.handle(_nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('size')) {
      context.handle(_sizeMeta, size.isAcceptableOrUnknown(data['size']!, _sizeMeta));
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('file')) {
      context.handle(_fileMeta, file.isAcceptableOrUnknown(data['file']!, _fileMeta));
    }
    if (data.containsKey('file_size')) {
      context.handle(_fileSizeMeta, fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta));
    }
    if (data.containsKey('attempts')) {
      context.handle(_attemptsMeta, attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta));
    }
    if (data.containsKey('last_error')) {
      context.handle(_lastErrorMeta, lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {garageId, clientId};
  @override
  LocalAttachment map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalAttachment(
      garageId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}garage_id'])!,
      clientId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}client_id'])!,
      vehicleId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}vehicle_id'])!,
      recordClientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_client_id'],
      ),
      kind: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}kind'])!,
      name: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      size: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}size'])!,
      file: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}file']),
      fileSize: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}file_size'])!,
      usedAt: $LocalAttachmentsTable.$converterusedAt.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}used_at'])!,
      ),
      syncStatus: $LocalAttachmentsTable.$convertersyncStatus.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      ),
      attempts: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}attempts'])!,
      lastError: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}last_error']),
      createdAt: $LocalAttachmentsTable.$convertercreatedAt.fromSql(
        attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      ),
    );
  }

  @override
  $LocalAttachmentsTable createAlias(String alias) {
    return $LocalAttachmentsTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, int> $converterusedAt = const _UtcMilliseconds();
  static JsonTypeConverter2<SyncStatus, String, String> $convertersyncStatus = const EnumNameConverter<SyncStatus>(
    SyncStatus.values,
  );
  static TypeConverter<DateTime, int> $convertercreatedAt = const _UtcMilliseconds();
}

class LocalAttachment extends DataClass implements Insertable<LocalAttachment> {
  final String garageId;
  final String clientId;
  final String vehicleId;

  /// Null for a document of the vehicle itself.
  final String? recordClientId;
  final String kind;
  final String name;
  final int size;

  /// The file on this device. Null when only the server has it. While [syncStatus] is not synced
  /// this is the only copy, and otherwise it can go whenever room is needed.
  final String? file;
  final int fileSize;
  final DateTime usedAt;
  final SyncStatus syncStatus;

  /// How often it was sent. Zero means the server cannot have it.
  final int attempts;
  final String? lastError;
  final DateTime createdAt;
  const LocalAttachment({
    required this.garageId,
    required this.clientId,
    required this.vehicleId,
    this.recordClientId,
    required this.kind,
    required this.name,
    required this.size,
    this.file,
    required this.fileSize,
    required this.usedAt,
    required this.syncStatus,
    required this.attempts,
    this.lastError,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['garage_id'] = Variable<String>(garageId);
    map['client_id'] = Variable<String>(clientId);
    map['vehicle_id'] = Variable<String>(vehicleId);
    if (!nullToAbsent || recordClientId != null) {
      map['record_client_id'] = Variable<String>(recordClientId);
    }
    map['kind'] = Variable<String>(kind);
    map['name'] = Variable<String>(name);
    map['size'] = Variable<int>(size);
    if (!nullToAbsent || file != null) {
      map['file'] = Variable<String>(file);
    }
    map['file_size'] = Variable<int>(fileSize);
    {
      map['used_at'] = Variable<int>($LocalAttachmentsTable.$converterusedAt.toSql(usedAt));
    }
    {
      map['sync_status'] = Variable<String>($LocalAttachmentsTable.$convertersyncStatus.toSql(syncStatus));
    }
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    {
      map['created_at'] = Variable<int>($LocalAttachmentsTable.$convertercreatedAt.toSql(createdAt));
    }
    return map;
  }

  LocalAttachmentsCompanion toCompanion(bool nullToAbsent) {
    return LocalAttachmentsCompanion(
      garageId: Value(garageId),
      clientId: Value(clientId),
      vehicleId: Value(vehicleId),
      recordClientId: recordClientId == null && nullToAbsent ? const Value.absent() : Value(recordClientId),
      kind: Value(kind),
      name: Value(name),
      size: Value(size),
      file: file == null && nullToAbsent ? const Value.absent() : Value(file),
      fileSize: Value(fileSize),
      usedAt: Value(usedAt),
      syncStatus: Value(syncStatus),
      attempts: Value(attempts),
      lastError: lastError == null && nullToAbsent ? const Value.absent() : Value(lastError),
      createdAt: Value(createdAt),
    );
  }

  factory LocalAttachment.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalAttachment(
      garageId: serializer.fromJson<String>(json['garageId']),
      clientId: serializer.fromJson<String>(json['clientId']),
      vehicleId: serializer.fromJson<String>(json['vehicleId']),
      recordClientId: serializer.fromJson<String?>(json['recordClientId']),
      kind: serializer.fromJson<String>(json['kind']),
      name: serializer.fromJson<String>(json['name']),
      size: serializer.fromJson<int>(json['size']),
      file: serializer.fromJson<String?>(json['file']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      usedAt: serializer.fromJson<DateTime>(json['usedAt']),
      syncStatus: $LocalAttachmentsTable.$convertersyncStatus.fromJson(serializer.fromJson<String>(json['syncStatus'])),
      attempts: serializer.fromJson<int>(json['attempts']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'garageId': serializer.toJson<String>(garageId),
      'clientId': serializer.toJson<String>(clientId),
      'vehicleId': serializer.toJson<String>(vehicleId),
      'recordClientId': serializer.toJson<String?>(recordClientId),
      'kind': serializer.toJson<String>(kind),
      'name': serializer.toJson<String>(name),
      'size': serializer.toJson<int>(size),
      'file': serializer.toJson<String?>(file),
      'fileSize': serializer.toJson<int>(fileSize),
      'usedAt': serializer.toJson<DateTime>(usedAt),
      'syncStatus': serializer.toJson<String>($LocalAttachmentsTable.$convertersyncStatus.toJson(syncStatus)),
      'attempts': serializer.toJson<int>(attempts),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  LocalAttachment copyWith({
    String? garageId,
    String? clientId,
    String? vehicleId,
    Value<String?> recordClientId = const Value.absent(),
    String? kind,
    String? name,
    int? size,
    Value<String?> file = const Value.absent(),
    int? fileSize,
    DateTime? usedAt,
    SyncStatus? syncStatus,
    int? attempts,
    Value<String?> lastError = const Value.absent(),
    DateTime? createdAt,
  }) => LocalAttachment(
    garageId: garageId ?? this.garageId,
    clientId: clientId ?? this.clientId,
    vehicleId: vehicleId ?? this.vehicleId,
    recordClientId: recordClientId.present ? recordClientId.value : this.recordClientId,
    kind: kind ?? this.kind,
    name: name ?? this.name,
    size: size ?? this.size,
    file: file.present ? file.value : this.file,
    fileSize: fileSize ?? this.fileSize,
    usedAt: usedAt ?? this.usedAt,
    syncStatus: syncStatus ?? this.syncStatus,
    attempts: attempts ?? this.attempts,
    lastError: lastError.present ? lastError.value : this.lastError,
    createdAt: createdAt ?? this.createdAt,
  );
  LocalAttachment copyWithCompanion(LocalAttachmentsCompanion data) {
    return LocalAttachment(
      garageId: data.garageId.present ? data.garageId.value : this.garageId,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      vehicleId: data.vehicleId.present ? data.vehicleId.value : this.vehicleId,
      recordClientId: data.recordClientId.present ? data.recordClientId.value : this.recordClientId,
      kind: data.kind.present ? data.kind.value : this.kind,
      name: data.name.present ? data.name.value : this.name,
      size: data.size.present ? data.size.value : this.size,
      file: data.file.present ? data.file.value : this.file,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      usedAt: data.usedAt.present ? data.usedAt.value : this.usedAt,
      syncStatus: data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalAttachment(')
          ..write('garageId: $garageId, ')
          ..write('clientId: $clientId, ')
          ..write('vehicleId: $vehicleId, ')
          ..write('recordClientId: $recordClientId, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('size: $size, ')
          ..write('file: $file, ')
          ..write('fileSize: $fileSize, ')
          ..write('usedAt: $usedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    garageId,
    clientId,
    vehicleId,
    recordClientId,
    kind,
    name,
    size,
    file,
    fileSize,
    usedAt,
    syncStatus,
    attempts,
    lastError,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalAttachment &&
          other.garageId == this.garageId &&
          other.clientId == this.clientId &&
          other.vehicleId == this.vehicleId &&
          other.recordClientId == this.recordClientId &&
          other.kind == this.kind &&
          other.name == this.name &&
          other.size == this.size &&
          other.file == this.file &&
          other.fileSize == this.fileSize &&
          other.usedAt == this.usedAt &&
          other.syncStatus == this.syncStatus &&
          other.attempts == this.attempts &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt);
}

class LocalAttachmentsCompanion extends UpdateCompanion<LocalAttachment> {
  final Value<String> garageId;
  final Value<String> clientId;
  final Value<String> vehicleId;
  final Value<String?> recordClientId;
  final Value<String> kind;
  final Value<String> name;
  final Value<int> size;
  final Value<String?> file;
  final Value<int> fileSize;
  final Value<DateTime> usedAt;
  final Value<SyncStatus> syncStatus;
  final Value<int> attempts;
  final Value<String?> lastError;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const LocalAttachmentsCompanion({
    this.garageId = const Value.absent(),
    this.clientId = const Value.absent(),
    this.vehicleId = const Value.absent(),
    this.recordClientId = const Value.absent(),
    this.kind = const Value.absent(),
    this.name = const Value.absent(),
    this.size = const Value.absent(),
    this.file = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.usedAt = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalAttachmentsCompanion.insert({
    required String garageId,
    required String clientId,
    required String vehicleId,
    this.recordClientId = const Value.absent(),
    required String kind,
    required String name,
    required int size,
    this.file = const Value.absent(),
    this.fileSize = const Value.absent(),
    required DateTime usedAt,
    required SyncStatus syncStatus,
    this.attempts = const Value.absent(),
    this.lastError = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : garageId = Value(garageId),
       clientId = Value(clientId),
       vehicleId = Value(vehicleId),
       kind = Value(kind),
       name = Value(name),
       size = Value(size),
       usedAt = Value(usedAt),
       syncStatus = Value(syncStatus),
       createdAt = Value(createdAt);
  static Insertable<LocalAttachment> custom({
    Expression<String>? garageId,
    Expression<String>? clientId,
    Expression<String>? vehicleId,
    Expression<String>? recordClientId,
    Expression<String>? kind,
    Expression<String>? name,
    Expression<int>? size,
    Expression<String>? file,
    Expression<int>? fileSize,
    Expression<int>? usedAt,
    Expression<String>? syncStatus,
    Expression<int>? attempts,
    Expression<String>? lastError,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (garageId != null) 'garage_id': garageId,
      if (clientId != null) 'client_id': clientId,
      if (vehicleId != null) 'vehicle_id': vehicleId,
      if (recordClientId != null) 'record_client_id': recordClientId,
      if (kind != null) 'kind': kind,
      if (name != null) 'name': name,
      if (size != null) 'size': size,
      if (file != null) 'file': file,
      if (fileSize != null) 'file_size': fileSize,
      if (usedAt != null) 'used_at': usedAt,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (attempts != null) 'attempts': attempts,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalAttachmentsCompanion copyWith({
    Value<String>? garageId,
    Value<String>? clientId,
    Value<String>? vehicleId,
    Value<String?>? recordClientId,
    Value<String>? kind,
    Value<String>? name,
    Value<int>? size,
    Value<String?>? file,
    Value<int>? fileSize,
    Value<DateTime>? usedAt,
    Value<SyncStatus>? syncStatus,
    Value<int>? attempts,
    Value<String?>? lastError,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return LocalAttachmentsCompanion(
      garageId: garageId ?? this.garageId,
      clientId: clientId ?? this.clientId,
      vehicleId: vehicleId ?? this.vehicleId,
      recordClientId: recordClientId ?? this.recordClientId,
      kind: kind ?? this.kind,
      name: name ?? this.name,
      size: size ?? this.size,
      file: file ?? this.file,
      fileSize: fileSize ?? this.fileSize,
      usedAt: usedAt ?? this.usedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (garageId.present) {
      map['garage_id'] = Variable<String>(garageId.value);
    }
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (vehicleId.present) {
      map['vehicle_id'] = Variable<String>(vehicleId.value);
    }
    if (recordClientId.present) {
      map['record_client_id'] = Variable<String>(recordClientId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (file.present) {
      map['file'] = Variable<String>(file.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (usedAt.present) {
      map['used_at'] = Variable<int>($LocalAttachmentsTable.$converterusedAt.toSql(usedAt.value));
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>($LocalAttachmentsTable.$convertersyncStatus.toSql(syncStatus.value));
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>($LocalAttachmentsTable.$convertercreatedAt.toSql(createdAt.value));
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalAttachmentsCompanion(')
          ..write('garageId: $garageId, ')
          ..write('clientId: $clientId, ')
          ..write('vehicleId: $vehicleId, ')
          ..write('recordClientId: $recordClientId, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('size: $size, ')
          ..write('file: $file, ')
          ..write('fileSize: $fileSize, ')
          ..write('usedAt: $usedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('attempts: $attempts, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalMetaTable extends LocalMeta with TableInfo<$LocalMetaTable, LocalMetaData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalMetaTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [name, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_meta';
  @override
  VerificationContext validateIntegrity(Insertable<LocalMetaData> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('name')) {
      context.handle(_nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('value')) {
      context.handle(_valueMeta, value.isAcceptableOrUnknown(data['value']!, _valueMeta));
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {name};
  @override
  LocalMetaData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalMetaData(
      name: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      value: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}value'])!,
    );
  }

  @override
  $LocalMetaTable createAlias(String alias) {
    return $LocalMetaTable(attachedDatabase, alias);
  }
}

class LocalMetaData extends DataClass implements Insertable<LocalMetaData> {
  final String name;
  final String value;
  const LocalMetaData({required this.name, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['name'] = Variable<String>(name);
    map['value'] = Variable<String>(value);
    return map;
  }

  LocalMetaCompanion toCompanion(bool nullToAbsent) {
    return LocalMetaCompanion(name: Value(name), value: Value(value));
  }

  factory LocalMetaData.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalMetaData(
      name: serializer.fromJson<String>(json['name']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'name': serializer.toJson<String>(name), 'value': serializer.toJson<String>(value)};
  }

  LocalMetaData copyWith({String? name, String? value}) =>
      LocalMetaData(name: name ?? this.name, value: value ?? this.value);
  LocalMetaData copyWithCompanion(LocalMetaCompanion data) {
    return LocalMetaData(
      name: data.name.present ? data.name.value : this.name,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalMetaData(')
          ..write('name: $name, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(name, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is LocalMetaData && other.name == this.name && other.value == this.value);
}

class LocalMetaCompanion extends UpdateCompanion<LocalMetaData> {
  final Value<String> name;
  final Value<String> value;
  final Value<int> rowid;
  const LocalMetaCompanion({
    this.name = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalMetaCompanion.insert({required String name, required String value, this.rowid = const Value.absent()})
    : name = Value(name),
      value = Value(value);
  static Insertable<LocalMetaData> custom({
    Expression<String>? name,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (name != null) 'name': name,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalMetaCompanion copyWith({Value<String>? name, Value<String>? value, Value<int>? rowid}) {
    return LocalMetaCompanion(name: name ?? this.name, value: value ?? this.value, rowid: rowid ?? this.rowid);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalMetaCompanion(')
          ..write('name: $name, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalPhotosTable extends LocalPhotos with TableInfo<$LocalPhotosTable, LocalPhoto> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPhotosTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _vehicleIdMeta = const VerificationMeta('vehicleId');
  @override
  late final GeneratedColumn<String> vehicleId = GeneratedColumn<String>(
    'vehicle_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta('version');
  @override
  late final GeneratedColumn<String> version = GeneratedColumn<String>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bytesMeta = const VerificationMeta('bytes');
  @override
  late final GeneratedColumn<Uint8List> bytes = GeneratedColumn<Uint8List>(
    'bytes',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [vehicleId, version, bytes];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_photos';
  @override
  VerificationContext validateIntegrity(Insertable<LocalPhoto> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('vehicle_id')) {
      context.handle(_vehicleIdMeta, vehicleId.isAcceptableOrUnknown(data['vehicle_id']!, _vehicleIdMeta));
    } else if (isInserting) {
      context.missing(_vehicleIdMeta);
    }
    if (data.containsKey('version')) {
      context.handle(_versionMeta, version.isAcceptableOrUnknown(data['version']!, _versionMeta));
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('bytes')) {
      context.handle(_bytesMeta, bytes.isAcceptableOrUnknown(data['bytes']!, _bytesMeta));
    } else if (isInserting) {
      context.missing(_bytesMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {vehicleId};
  @override
  LocalPhoto map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPhoto(
      vehicleId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}vehicle_id'])!,
      version: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}version'])!,
      bytes: attachedDatabase.typeMapping.read(DriftSqlType.blob, data['${effectivePrefix}bytes'])!,
    );
  }

  @override
  $LocalPhotosTable createAlias(String alias) {
    return $LocalPhotosTable(attachedDatabase, alias);
  }
}

class LocalPhoto extends DataClass implements Insertable<LocalPhoto> {
  final String vehicleId;
  final String version;
  final Uint8List bytes;
  const LocalPhoto({required this.vehicleId, required this.version, required this.bytes});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['vehicle_id'] = Variable<String>(vehicleId);
    map['version'] = Variable<String>(version);
    map['bytes'] = Variable<Uint8List>(bytes);
    return map;
  }

  LocalPhotosCompanion toCompanion(bool nullToAbsent) {
    return LocalPhotosCompanion(vehicleId: Value(vehicleId), version: Value(version), bytes: Value(bytes));
  }

  factory LocalPhoto.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPhoto(
      vehicleId: serializer.fromJson<String>(json['vehicleId']),
      version: serializer.fromJson<String>(json['version']),
      bytes: serializer.fromJson<Uint8List>(json['bytes']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'vehicleId': serializer.toJson<String>(vehicleId),
      'version': serializer.toJson<String>(version),
      'bytes': serializer.toJson<Uint8List>(bytes),
    };
  }

  LocalPhoto copyWith({String? vehicleId, String? version, Uint8List? bytes}) =>
      LocalPhoto(vehicleId: vehicleId ?? this.vehicleId, version: version ?? this.version, bytes: bytes ?? this.bytes);
  LocalPhoto copyWithCompanion(LocalPhotosCompanion data) {
    return LocalPhoto(
      vehicleId: data.vehicleId.present ? data.vehicleId.value : this.vehicleId,
      version: data.version.present ? data.version.value : this.version,
      bytes: data.bytes.present ? data.bytes.value : this.bytes,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPhoto(')
          ..write('vehicleId: $vehicleId, ')
          ..write('version: $version, ')
          ..write('bytes: $bytes')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(vehicleId, version, $driftBlobEquality.hash(bytes));
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPhoto &&
          other.vehicleId == this.vehicleId &&
          other.version == this.version &&
          $driftBlobEquality.equals(other.bytes, this.bytes));
}

class LocalPhotosCompanion extends UpdateCompanion<LocalPhoto> {
  final Value<String> vehicleId;
  final Value<String> version;
  final Value<Uint8List> bytes;
  final Value<int> rowid;
  const LocalPhotosCompanion({
    this.vehicleId = const Value.absent(),
    this.version = const Value.absent(),
    this.bytes = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPhotosCompanion.insert({
    required String vehicleId,
    required String version,
    required Uint8List bytes,
    this.rowid = const Value.absent(),
  }) : vehicleId = Value(vehicleId),
       version = Value(version),
       bytes = Value(bytes);
  static Insertable<LocalPhoto> custom({
    Expression<String>? vehicleId,
    Expression<String>? version,
    Expression<Uint8List>? bytes,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (vehicleId != null) 'vehicle_id': vehicleId,
      if (version != null) 'version': version,
      if (bytes != null) 'bytes': bytes,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPhotosCompanion copyWith({
    Value<String>? vehicleId,
    Value<String>? version,
    Value<Uint8List>? bytes,
    Value<int>? rowid,
  }) {
    return LocalPhotosCompanion(
      vehicleId: vehicleId ?? this.vehicleId,
      version: version ?? this.version,
      bytes: bytes ?? this.bytes,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (vehicleId.present) {
      map['vehicle_id'] = Variable<String>(vehicleId.value);
    }
    if (version.present) {
      map['version'] = Variable<String>(version.value);
    }
    if (bytes.present) {
      map['bytes'] = Variable<Uint8List>(bytes.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPhotosCompanion(')
          ..write('vehicleId: $vehicleId, ')
          ..write('version: $version, ')
          ..write('bytes: $bytes, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$LocalDatabase extends GeneratedDatabase {
  _$LocalDatabase(QueryExecutor e) : super(e);
  $LocalDatabaseManager get managers => $LocalDatabaseManager(this);
  late final $LocalRecordsTable localRecords = $LocalRecordsTable(this);
  late final $LocalAttachmentsTable localAttachments = $LocalAttachmentsTable(this);
  late final $LocalMetaTable localMeta = $LocalMetaTable(this);
  late final $LocalPhotosTable localPhotos = $LocalPhotosTable(this);
  late final Index localRecordsTimeline = Index(
    'local_records_timeline',
    'CREATE INDEX local_records_timeline ON local_records (garage_id, occurred_at)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localRecords,
    localAttachments,
    localMeta,
    localPhotos,
    localRecordsTimeline,
  ];
}

typedef $$LocalRecordsTableCreateCompanionBuilder = LocalRecordsCompanion Function({
  required String garageId,
  required String clientId,
  Value<String?> serverId,
  required String vehicleId,
  required String recordType,
  required DateTime occurredAt,
  Value<String> description,
  Value<String> notes,
  Value<String?> totalAmount,
  Value<String?> fuelJson,
  Value<String?> chargingJson,
  Value<String?> expenseJson,
  Value<String?> noteJson,
  Value<String> currency,
  Value<String?> maintenanceJson,
  Value<String?> completesJson,
  Value<String?> authorId,
  Value<int?> version,
  Value<String?> enteredValue,
  Value<DistanceUnit?> enteredUnit,
  Value<String?> odometerKm,
  Value<MeterChange> meterChange,
  Value<String?> meterEnd,
  required SyncStatus syncStatus,
  Value<int> attempts,
  Value<String?> lastError,
  Value<String?> lastErrorFields,
  required DateTime createdLocalAt,
  Value<int> rowid,
});
typedef $$LocalRecordsTableUpdateCompanionBuilder = LocalRecordsCompanion Function({
  Value<String> garageId,
  Value<String> clientId,
  Value<String?> serverId,
  Value<String> vehicleId,
  Value<String> recordType,
  Value<DateTime> occurredAt,
  Value<String> description,
  Value<String> notes,
  Value<String?> totalAmount,
  Value<String?> fuelJson,
  Value<String?> chargingJson,
  Value<String?> expenseJson,
  Value<String?> noteJson,
  Value<String> currency,
  Value<String?> maintenanceJson,
  Value<String?> completesJson,
  Value<String?> authorId,
  Value<int?> version,
  Value<String?> enteredValue,
  Value<DistanceUnit?> enteredUnit,
  Value<String?> odometerKm,
  Value<MeterChange> meterChange,
  Value<String?> meterEnd,
  Value<SyncStatus> syncStatus,
  Value<int> attempts,
  Value<String?> lastError,
  Value<String?> lastErrorFields,
  Value<DateTime> createdLocalAt,
  Value<int> rowid,
});

class $$LocalRecordsTableFilterComposer extends Composer<_$LocalDatabase, $LocalRecordsTable> {
  $$LocalRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get garageId =>
      $composableBuilder(column: $table.garageId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get vehicleId =>
      $composableBuilder(column: $table.vehicleId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get recordType =>
      $composableBuilder(column: $table.recordType, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<DateTime, DateTime, int> get occurredAt =>
      $composableBuilder(column: $table.occurredAt, builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get description =>
      $composableBuilder(column: $table.description, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get totalAmount =>
      $composableBuilder(column: $table.totalAmount, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get fuelJson =>
      $composableBuilder(column: $table.fuelJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get chargingJson =>
      $composableBuilder(column: $table.chargingJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get expenseJson =>
      $composableBuilder(column: $table.expenseJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get noteJson =>
      $composableBuilder(column: $table.noteJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get maintenanceJson =>
      $composableBuilder(column: $table.maintenanceJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get completesJson =>
      $composableBuilder(column: $table.completesJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get enteredValue =>
      $composableBuilder(column: $table.enteredValue, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<DistanceUnit?, DistanceUnit, String> get enteredUnit =>
      $composableBuilder(column: $table.enteredUnit, builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get odometerKm =>
      $composableBuilder(column: $table.odometerKm, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<MeterChange, MeterChange, String> get meterChange =>
      $composableBuilder(column: $table.meterChange, builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get meterEnd =>
      $composableBuilder(column: $table.meterEnd, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<SyncStatus, SyncStatus, String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastErrorFields =>
      $composableBuilder(column: $table.lastErrorFields, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<DateTime, DateTime, int> get createdLocalAt =>
      $composableBuilder(column: $table.createdLocalAt, builder: (column) => ColumnWithTypeConverterFilters(column));
}

class $$LocalRecordsTableOrderingComposer extends Composer<_$LocalDatabase, $LocalRecordsTable> {
  $$LocalRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get garageId =>
      $composableBuilder(column: $table.garageId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get vehicleId =>
      $composableBuilder(column: $table.vehicleId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get recordType =>
      $composableBuilder(column: $table.recordType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get occurredAt =>
      $composableBuilder(column: $table.occurredAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get description =>
      $composableBuilder(column: $table.description, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get totalAmount =>
      $composableBuilder(column: $table.totalAmount, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get fuelJson =>
      $composableBuilder(column: $table.fuelJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get chargingJson =>
      $composableBuilder(column: $table.chargingJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get expenseJson =>
      $composableBuilder(column: $table.expenseJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get noteJson =>
      $composableBuilder(column: $table.noteJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get maintenanceJson =>
      $composableBuilder(column: $table.maintenanceJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get completesJson =>
      $composableBuilder(column: $table.completesJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get enteredValue =>
      $composableBuilder(column: $table.enteredValue, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get enteredUnit =>
      $composableBuilder(column: $table.enteredUnit, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get odometerKm =>
      $composableBuilder(column: $table.odometerKm, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get meterChange =>
      $composableBuilder(column: $table.meterChange, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get meterEnd =>
      $composableBuilder(column: $table.meterEnd, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastErrorFields =>
      $composableBuilder(column: $table.lastErrorFields, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdLocalAt =>
      $composableBuilder(column: $table.createdLocalAt, builder: (column) => ColumnOrderings(column));
}

class $$LocalRecordsTableAnnotationComposer extends Composer<_$LocalDatabase, $LocalRecordsTable> {
  $$LocalRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get garageId => $composableBuilder(column: $table.garageId, builder: (column) => column);

  GeneratedColumn<String> get clientId => $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<String> get vehicleId => $composableBuilder(column: $table.vehicleId, builder: (column) => column);

  GeneratedColumn<String> get recordType => $composableBuilder(column: $table.recordType, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, int> get occurredAt =>
      $composableBuilder(column: $table.occurredAt, builder: (column) => column);

  GeneratedColumn<String> get description =>
      $composableBuilder(column: $table.description, builder: (column) => column);

  GeneratedColumn<String> get notes => $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get totalAmount =>
      $composableBuilder(column: $table.totalAmount, builder: (column) => column);

  GeneratedColumn<String> get fuelJson => $composableBuilder(column: $table.fuelJson, builder: (column) => column);

  GeneratedColumn<String> get chargingJson =>
      $composableBuilder(column: $table.chargingJson, builder: (column) => column);

  GeneratedColumn<String> get expenseJson =>
      $composableBuilder(column: $table.expenseJson, builder: (column) => column);

  GeneratedColumn<String> get noteJson => $composableBuilder(column: $table.noteJson, builder: (column) => column);

  GeneratedColumn<String> get currency => $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<String> get maintenanceJson =>
      $composableBuilder(column: $table.maintenanceJson, builder: (column) => column);

  GeneratedColumn<String> get completesJson =>
      $composableBuilder(column: $table.completesJson, builder: (column) => column);

  GeneratedColumn<String> get authorId => $composableBuilder(column: $table.authorId, builder: (column) => column);

  GeneratedColumn<int> get version => $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get enteredValue =>
      $composableBuilder(column: $table.enteredValue, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DistanceUnit?, String> get enteredUnit =>
      $composableBuilder(column: $table.enteredUnit, builder: (column) => column);

  GeneratedColumn<String> get odometerKm => $composableBuilder(column: $table.odometerKm, builder: (column) => column);

  GeneratedColumnWithTypeConverter<MeterChange, String> get meterChange =>
      $composableBuilder(column: $table.meterChange, builder: (column) => column);

  GeneratedColumn<String> get meterEnd => $composableBuilder(column: $table.meterEnd, builder: (column) => column);

  GeneratedColumnWithTypeConverter<SyncStatus, String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<int> get attempts => $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get lastError => $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<String> get lastErrorFields =>
      $composableBuilder(column: $table.lastErrorFields, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, int> get createdLocalAt =>
      $composableBuilder(column: $table.createdLocalAt, builder: (column) => column);
}

class $$LocalRecordsTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $LocalRecordsTable,
          LocalRecord,
          $$LocalRecordsTableFilterComposer,
          $$LocalRecordsTableOrderingComposer,
          $$LocalRecordsTableAnnotationComposer,
          $$LocalRecordsTableCreateCompanionBuilder,
          $$LocalRecordsTableUpdateCompanionBuilder,
          (LocalRecord, BaseReferences<_$LocalDatabase, $LocalRecordsTable, LocalRecord>),
          LocalRecord,
          PrefetchHooks Function()
        > {
  $$LocalRecordsTableTableManager(_$LocalDatabase db, $LocalRecordsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$LocalRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$LocalRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$LocalRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> garageId = const Value.absent(),
                Value<String> clientId = const Value.absent(),
                Value<String?> serverId = const Value.absent(),
                Value<String> vehicleId = const Value.absent(),
                Value<String> recordType = const Value.absent(),
                Value<DateTime> occurredAt = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String> notes = const Value.absent(),
                Value<String?> totalAmount = const Value.absent(),
                Value<String?> fuelJson = const Value.absent(),
                Value<String?> chargingJson = const Value.absent(),
                Value<String?> expenseJson = const Value.absent(),
                Value<String?> noteJson = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<String?> maintenanceJson = const Value.absent(),
                Value<String?> completesJson = const Value.absent(),
                Value<String?> authorId = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<String?> enteredValue = const Value.absent(),
                Value<DistanceUnit?> enteredUnit = const Value.absent(),
                Value<String?> odometerKm = const Value.absent(),
                Value<MeterChange> meterChange = const Value.absent(),
                Value<String?> meterEnd = const Value.absent(),
                Value<SyncStatus> syncStatus = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<String?> lastErrorFields = const Value.absent(),
                Value<DateTime> createdLocalAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalRecordsCompanion(
                garageId: garageId,
                clientId: clientId,
                serverId: serverId,
                vehicleId: vehicleId,
                recordType: recordType,
                occurredAt: occurredAt,
                description: description,
                notes: notes,
                totalAmount: totalAmount,
                fuelJson: fuelJson,
                chargingJson: chargingJson,
                expenseJson: expenseJson,
                noteJson: noteJson,
                currency: currency,
                maintenanceJson: maintenanceJson,
                completesJson: completesJson,
                authorId: authorId,
                version: version,
                enteredValue: enteredValue,
                enteredUnit: enteredUnit,
                odometerKm: odometerKm,
                meterChange: meterChange,
                meterEnd: meterEnd,
                syncStatus: syncStatus,
                attempts: attempts,
                lastError: lastError,
                lastErrorFields: lastErrorFields,
                createdLocalAt: createdLocalAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String garageId,
                required String clientId,
                Value<String?> serverId = const Value.absent(),
                required String vehicleId,
                required String recordType,
                required DateTime occurredAt,
                Value<String> description = const Value.absent(),
                Value<String> notes = const Value.absent(),
                Value<String?> totalAmount = const Value.absent(),
                Value<String?> fuelJson = const Value.absent(),
                Value<String?> chargingJson = const Value.absent(),
                Value<String?> expenseJson = const Value.absent(),
                Value<String?> noteJson = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<String?> maintenanceJson = const Value.absent(),
                Value<String?> completesJson = const Value.absent(),
                Value<String?> authorId = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<String?> enteredValue = const Value.absent(),
                Value<DistanceUnit?> enteredUnit = const Value.absent(),
                Value<String?> odometerKm = const Value.absent(),
                Value<MeterChange> meterChange = const Value.absent(),
                Value<String?> meterEnd = const Value.absent(),
                required SyncStatus syncStatus,
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<String?> lastErrorFields = const Value.absent(),
                required DateTime createdLocalAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalRecordsCompanion.insert(
                garageId: garageId,
                clientId: clientId,
                serverId: serverId,
                vehicleId: vehicleId,
                recordType: recordType,
                occurredAt: occurredAt,
                description: description,
                notes: notes,
                totalAmount: totalAmount,
                fuelJson: fuelJson,
                chargingJson: chargingJson,
                expenseJson: expenseJson,
                noteJson: noteJson,
                currency: currency,
                maintenanceJson: maintenanceJson,
                completesJson: completesJson,
                authorId: authorId,
                version: version,
                enteredValue: enteredValue,
                enteredUnit: enteredUnit,
                odometerKm: odometerKm,
                meterChange: meterChange,
                meterEnd: meterEnd,
                syncStatus: syncStatus,
                attempts: attempts,
                lastError: lastError,
                lastErrorFields: lastErrorFields,
                createdLocalAt: createdLocalAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalRecordsTable, LocalRecord>(table),
                  BaseReferences<_$LocalDatabase, $LocalRecordsTable, LocalRecord>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $LocalRecordsTable,
      LocalRecord,
      $$LocalRecordsTableFilterComposer,
      $$LocalRecordsTableOrderingComposer,
      $$LocalRecordsTableAnnotationComposer,
      $$LocalRecordsTableCreateCompanionBuilder,
      $$LocalRecordsTableUpdateCompanionBuilder,
      (LocalRecord, BaseReferences<_$LocalDatabase, $LocalRecordsTable, LocalRecord>),
      LocalRecord,
      PrefetchHooks Function()
    >;
typedef $$LocalAttachmentsTableCreateCompanionBuilder = LocalAttachmentsCompanion Function({
  required String garageId,
  required String clientId,
  required String vehicleId,
  Value<String?> recordClientId,
  required String kind,
  required String name,
  required int size,
  Value<String?> file,
  Value<int> fileSize,
  required DateTime usedAt,
  required SyncStatus syncStatus,
  Value<int> attempts,
  Value<String?> lastError,
  required DateTime createdAt,
  Value<int> rowid,
});
typedef $$LocalAttachmentsTableUpdateCompanionBuilder = LocalAttachmentsCompanion Function({
  Value<String> garageId,
  Value<String> clientId,
  Value<String> vehicleId,
  Value<String?> recordClientId,
  Value<String> kind,
  Value<String> name,
  Value<int> size,
  Value<String?> file,
  Value<int> fileSize,
  Value<DateTime> usedAt,
  Value<SyncStatus> syncStatus,
  Value<int> attempts,
  Value<String?> lastError,
  Value<DateTime> createdAt,
  Value<int> rowid,
});

class $$LocalAttachmentsTableFilterComposer extends Composer<_$LocalDatabase, $LocalAttachmentsTable> {
  $$LocalAttachmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get garageId =>
      $composableBuilder(column: $table.garageId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get vehicleId =>
      $composableBuilder(column: $table.vehicleId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get recordClientId =>
      $composableBuilder(column: $table.recordClientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get size => $composableBuilder(column: $table.size, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get file => $composableBuilder(column: $table.file, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<DateTime, DateTime, int> get usedAt =>
      $composableBuilder(column: $table.usedAt, builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<SyncStatus, SyncStatus, String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<DateTime, DateTime, int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnWithTypeConverterFilters(column));
}

class $$LocalAttachmentsTableOrderingComposer extends Composer<_$LocalDatabase, $LocalAttachmentsTable> {
  $$LocalAttachmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get garageId =>
      $composableBuilder(column: $table.garageId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get vehicleId =>
      $composableBuilder(column: $table.vehicleId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get recordClientId =>
      $composableBuilder(column: $table.recordClientId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get file =>
      $composableBuilder(column: $table.file, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get usedAt =>
      $composableBuilder(column: $table.usedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnOrderings(column));
}

class $$LocalAttachmentsTableAnnotationComposer extends Composer<_$LocalDatabase, $LocalAttachmentsTable> {
  $$LocalAttachmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get garageId => $composableBuilder(column: $table.garageId, builder: (column) => column);

  GeneratedColumn<String> get clientId => $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get vehicleId => $composableBuilder(column: $table.vehicleId, builder: (column) => column);

  GeneratedColumn<String> get recordClientId =>
      $composableBuilder(column: $table.recordClientId, builder: (column) => column);

  GeneratedColumn<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get name => $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get size => $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<String> get file => $composableBuilder(column: $table.file, builder: (column) => column);

  GeneratedColumn<int> get fileSize => $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, int> get usedAt =>
      $composableBuilder(column: $table.usedAt, builder: (column) => column);

  GeneratedColumnWithTypeConverter<SyncStatus, String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<int> get attempts => $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get lastError => $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$LocalAttachmentsTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $LocalAttachmentsTable,
          LocalAttachment,
          $$LocalAttachmentsTableFilterComposer,
          $$LocalAttachmentsTableOrderingComposer,
          $$LocalAttachmentsTableAnnotationComposer,
          $$LocalAttachmentsTableCreateCompanionBuilder,
          $$LocalAttachmentsTableUpdateCompanionBuilder,
          (LocalAttachment, BaseReferences<_$LocalDatabase, $LocalAttachmentsTable, LocalAttachment>),
          LocalAttachment,
          PrefetchHooks Function()
        > {
  $$LocalAttachmentsTableTableManager(_$LocalDatabase db, $LocalAttachmentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$LocalAttachmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$LocalAttachmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$LocalAttachmentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> garageId = const Value.absent(),
                Value<String> clientId = const Value.absent(),
                Value<String> vehicleId = const Value.absent(),
                Value<String?> recordClientId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<String?> file = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<DateTime> usedAt = const Value.absent(),
                Value<SyncStatus> syncStatus = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalAttachmentsCompanion(
                garageId: garageId,
                clientId: clientId,
                vehicleId: vehicleId,
                recordClientId: recordClientId,
                kind: kind,
                name: name,
                size: size,
                file: file,
                fileSize: fileSize,
                usedAt: usedAt,
                syncStatus: syncStatus,
                attempts: attempts,
                lastError: lastError,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String garageId,
                required String clientId,
                required String vehicleId,
                Value<String?> recordClientId = const Value.absent(),
                required String kind,
                required String name,
                required int size,
                Value<String?> file = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                required DateTime usedAt,
                required SyncStatus syncStatus,
                Value<int> attempts = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalAttachmentsCompanion.insert(
                garageId: garageId,
                clientId: clientId,
                vehicleId: vehicleId,
                recordClientId: recordClientId,
                kind: kind,
                name: name,
                size: size,
                file: file,
                fileSize: fileSize,
                usedAt: usedAt,
                syncStatus: syncStatus,
                attempts: attempts,
                lastError: lastError,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalAttachmentsTable, LocalAttachment>(table),
                  BaseReferences<_$LocalDatabase, $LocalAttachmentsTable, LocalAttachment>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalAttachmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $LocalAttachmentsTable,
      LocalAttachment,
      $$LocalAttachmentsTableFilterComposer,
      $$LocalAttachmentsTableOrderingComposer,
      $$LocalAttachmentsTableAnnotationComposer,
      $$LocalAttachmentsTableCreateCompanionBuilder,
      $$LocalAttachmentsTableUpdateCompanionBuilder,
      (LocalAttachment, BaseReferences<_$LocalDatabase, $LocalAttachmentsTable, LocalAttachment>),
      LocalAttachment,
      PrefetchHooks Function()
    >;
typedef $$LocalMetaTableCreateCompanionBuilder = LocalMetaCompanion Function({
  required String name,
  required String value,
  Value<int> rowid,
});
typedef $$LocalMetaTableUpdateCompanionBuilder = LocalMetaCompanion Function({
  Value<String> name,
  Value<String> value,
  Value<int> rowid,
});

class $$LocalMetaTableFilterComposer extends Composer<_$LocalDatabase, $LocalMetaTable> {
  $$LocalMetaTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get name => $composableBuilder(column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => ColumnFilters(column));
}

class $$LocalMetaTableOrderingComposer extends Composer<_$LocalDatabase, $LocalMetaTable> {
  $$LocalMetaTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => ColumnOrderings(column));
}

class $$LocalMetaTableAnnotationComposer extends Composer<_$LocalDatabase, $LocalMetaTable> {
  $$LocalMetaTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get name => $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get value => $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$LocalMetaTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $LocalMetaTable,
          LocalMetaData,
          $$LocalMetaTableFilterComposer,
          $$LocalMetaTableOrderingComposer,
          $$LocalMetaTableAnnotationComposer,
          $$LocalMetaTableCreateCompanionBuilder,
          $$LocalMetaTableUpdateCompanionBuilder,
          (LocalMetaData, BaseReferences<_$LocalDatabase, $LocalMetaTable, LocalMetaData>),
          LocalMetaData,
          PrefetchHooks Function()
        > {
  $$LocalMetaTableTableManager(_$LocalDatabase db, $LocalMetaTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$LocalMetaTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$LocalMetaTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$LocalMetaTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> name = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => LocalMetaCompanion(name: name, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String name,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => LocalMetaCompanion.insert(name: name, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalMetaTable, LocalMetaData>(table),
                  BaseReferences<_$LocalDatabase, $LocalMetaTable, LocalMetaData>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalMetaTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $LocalMetaTable,
      LocalMetaData,
      $$LocalMetaTableFilterComposer,
      $$LocalMetaTableOrderingComposer,
      $$LocalMetaTableAnnotationComposer,
      $$LocalMetaTableCreateCompanionBuilder,
      $$LocalMetaTableUpdateCompanionBuilder,
      (LocalMetaData, BaseReferences<_$LocalDatabase, $LocalMetaTable, LocalMetaData>),
      LocalMetaData,
      PrefetchHooks Function()
    >;
typedef $$LocalPhotosTableCreateCompanionBuilder = LocalPhotosCompanion Function({
  required String vehicleId,
  required String version,
  required Uint8List bytes,
  Value<int> rowid,
});
typedef $$LocalPhotosTableUpdateCompanionBuilder = LocalPhotosCompanion Function({
  Value<String> vehicleId,
  Value<String> version,
  Value<Uint8List> bytes,
  Value<int> rowid,
});

class $$LocalPhotosTableFilterComposer extends Composer<_$LocalDatabase, $LocalPhotosTable> {
  $$LocalPhotosTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get vehicleId =>
      $composableBuilder(column: $table.vehicleId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get version =>
      $composableBuilder(column: $table.version, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => ColumnFilters(column));
}

class $$LocalPhotosTableOrderingComposer extends Composer<_$LocalDatabase, $LocalPhotosTable> {
  $$LocalPhotosTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get vehicleId =>
      $composableBuilder(column: $table.vehicleId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get version =>
      $composableBuilder(column: $table.version, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => ColumnOrderings(column));
}

class $$LocalPhotosTableAnnotationComposer extends Composer<_$LocalDatabase, $LocalPhotosTable> {
  $$LocalPhotosTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get vehicleId => $composableBuilder(column: $table.vehicleId, builder: (column) => column);

  GeneratedColumn<String> get version => $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<Uint8List> get bytes => $composableBuilder(column: $table.bytes, builder: (column) => column);
}

class $$LocalPhotosTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $LocalPhotosTable,
          LocalPhoto,
          $$LocalPhotosTableFilterComposer,
          $$LocalPhotosTableOrderingComposer,
          $$LocalPhotosTableAnnotationComposer,
          $$LocalPhotosTableCreateCompanionBuilder,
          $$LocalPhotosTableUpdateCompanionBuilder,
          (LocalPhoto, BaseReferences<_$LocalDatabase, $LocalPhotosTable, LocalPhoto>),
          LocalPhoto,
          PrefetchHooks Function()
        > {
  $$LocalPhotosTableTableManager(_$LocalDatabase db, $LocalPhotosTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$LocalPhotosTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$LocalPhotosTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$LocalPhotosTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> vehicleId = const Value.absent(),
            Value<String> version = const Value.absent(),
            Value<Uint8List> bytes = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => LocalPhotosCompanion(vehicleId: vehicleId, version: version, bytes: bytes, rowid: rowid),
          createCompanionCallback: ({
            required String vehicleId,
            required String version,
            required Uint8List bytes,
            Value<int> rowid = const Value.absent(),
          }) => LocalPhotosCompanion.insert(vehicleId: vehicleId, version: version, bytes: bytes, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalPhotosTable, LocalPhoto>(table),
                  BaseReferences<_$LocalDatabase, $LocalPhotosTable, LocalPhoto>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPhotosTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $LocalPhotosTable,
      LocalPhoto,
      $$LocalPhotosTableFilterComposer,
      $$LocalPhotosTableOrderingComposer,
      $$LocalPhotosTableAnnotationComposer,
      $$LocalPhotosTableCreateCompanionBuilder,
      $$LocalPhotosTableUpdateCompanionBuilder,
      (LocalPhoto, BaseReferences<_$LocalDatabase, $LocalPhotosTable, LocalPhoto>),
      LocalPhoto,
      PrefetchHooks Function()
    >;

class $LocalDatabaseManager {
  final _$LocalDatabase _db;
  $LocalDatabaseManager(this._db);
  $$LocalRecordsTableTableManager get localRecords => $$LocalRecordsTableTableManager(_db, _db.localRecords);
  $$LocalAttachmentsTableTableManager get localAttachments =>
      $$LocalAttachmentsTableTableManager(_db, _db.localAttachments);
  $$LocalMetaTableTableManager get localMeta => $$LocalMetaTableTableManager(_db, _db.localMeta);
  $$LocalPhotosTableTableManager get localPhotos => $$LocalPhotosTableTableManager(_db, _db.localPhotos);
}
