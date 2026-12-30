import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/api_failure.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/sync/sync_engine.dart';

import 'support.dart';

const garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';

/// The tables as version 1 made them, with one record that still waits.
const _version1 =
    '''
CREATE TABLE local_records (garage_id TEXT NOT NULL, client_id TEXT NOT NULL, server_id TEXT NULL,
  vehicle_id TEXT NOT NULL, record_type TEXT NOT NULL, occurred_at INTEGER NOT NULL,
  description TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '', total_amount TEXT NULL,
  currency TEXT NOT NULL DEFAULT '', author_id TEXT NULL, version INTEGER NULL, entered_value TEXT NULL,
  entered_unit TEXT NULL, odometer_km TEXT NULL, sync_status TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT NULL, created_local_at INTEGER NOT NULL,
  PRIMARY KEY (garage_id, client_id));
CREATE INDEX local_records_timeline ON local_records (garage_id, occurred_at);
CREATE TABLE local_meta (name TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (name));
INSERT INTO local_records (garage_id, client_id, vehicle_id, record_type, occurred_at, entered_value,
  entered_unit, odometer_km, sync_status, created_local_at)
  VALUES ('$garage', 'old', 'x', 'reading', 1766000000000, '18204', 'km', '18204', 'pending', 1766000000000);
PRAGMA user_version = 1;
''';

NewReading reading(String id, {String value = '18742.5', String notes = '', String vehicle = 'x'}) => NewReading(
  clientId: id,
  garageId: garage,
  vehicleId: vehicle,
  occurredAt: DateTime.utc(2026, 12, 29, 7, 5, 0, 125, 900),
  value: Decimal.parse(value),
  unit: DistanceUnit.km,
  km: Decimal.parse(value),
  notes: notes,
);

/// What local storage promises, and what a sync pass does with it. No screens here.
void main() {
  late FakeStorage storage;
  late LocalStore store;
  late FakeServer server;
  late SyncEngine engine;

  SyncEngine engineFor(LocalStore store) {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
      ..httpClientAdapter = server;
    return syncEngine(store, storage, dio);
  }

  setUp(() {
    storage = FakeStorage();
    store = LocalStore(storage.open, 'sari');
    addTearDown(() => store.close());
    server = FakeServer(signedIn: true);
    engine = engineFor(store);
  });

  Future<List<LocalRecord>> records() => store.watchRecords(garage).first;

  test('a note stays pending if the server drops its link', () async {
    final entry = NewRecord(
      clientId: 'one',
      garageId: garage,
      vehicleId: 'x',
      occurredAt: DateTime.utc(2026, 12, 14, 1, 20),
      notes: 'Rain',
      note: const Note(relatedId: 'work'),
    );
    await store.addRecord(entry);
    final answer = <String, Object?>{
      ...readingRecord('one', notes: 'Rain'),
      'record_type': 'note',
      'reading': null,
      'note': {'tags': <String>[]},
    };
    server.refusals['POST notes'] = (200, answer);
    await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
    expect((await store.waiting(refused: false)).single.note?.relatedId, 'work');
    server.refusals['POST notes'] = (
      200,
      {
        ...answer,
        'note': {'tags': <String>[], 'related_id': 'work'},
      },
    );
    await engine.push();
    expect((await records()).single.syncStatus, SyncStatus.synced);
  });

  test('an offline correction keeps its identity and rejects a racing edit or upload', () async {
    await store.addReading(reading('one'));
    final original = (await records()).single;
    final edit = reading('one', value: '20').correct(original);
    expect(await store.correctUnsent(original, edit), isTrue);
    expect(await store.correctUnsent(original, reading('one', value: '30').correct(original)), isFalse);
    await store.close();
    store = LocalStore(storage.open, 'sari');
    final corrected = (await records()).single;
    expect(corrected.enteredValue, '20');
    expect(await store.beginAttempt(original), corrected);
    expect(await store.correctUnsent(corrected, original), isFalse);
    expect((await records()).single.enteredValue, '20');
  });

  test('expired history accepts an older restored version and keeps a correction for review', () async {
    server.records = [
      {...readingRecord('one', value: '50'), 'version': 2},
    ];
    await engine.pull(garage);
    final proposal = reading('one', value: '60').correct((await records()).single);
    await store.preserveCorrection(proposal);
    server.records = [readingRecord('one', value: '40')];
    server.changePages[null] = {'cursor': 'restored'};
    await engine.pull(garage);
    expect((await records()).single.enteredValue, '40');
    expect((await store.watchCorrections(garage).first)['one'], proposal);
    await store.clearCopies();
    expect((await store.watchCorrections(garage).first)['one'], proposal);
  });

  test('late upload and edit answers cannot reverse a newer version or deletion', () async {
    await store.addReading(reading('one'));
    await engine.push();
    final original = TimelineRecord.fromJson(server.records.single);
    final edited = TimelineRecord.fromJson({...readingRecord('one', value: '50'), 'version': 2});
    await store.accept(edited, correction: true);
    await store.accept(original);
    await engine.pull(garage);
    expect((await records()).single.enteredValue, '50');
    server.records.clear();
    server.removedRecords.add('one');
    await engine.pull(garage);
    await store.accept(edited, correction: true);
    await store.accept(original);
    expect(await records(), isEmpty);
  });

  group('saving', () {
    test('a reading waits in storage with everything it needs, and survives a restart', () async {
      expect(await store.addReading(reading('one', notes: 'Bandung')), 'one');
      await store.close();
      store = LocalStore(storage.open, 'sari');
      final [saved] = await records();
      expect((saved.clientId, saved.vehicleId, saved.recordType), ('one', 'x', 'reading'));
      expect((saved.enteredValue, saved.enteredUnit, saved.odometerKm), ('18742.5', DistanceUnit.km, '18742.5'));
      expect(saved.occurredAt, DateTime.utc(2026, 12, 29, 7, 5, 0, 125));
      expect((saved.syncStatus, saved.attempts, saved.lastError, saved.serverId), (SyncStatus.pending, 0, null, null));
      expect(saved.notes, 'Bandung');
      expect(await store.watchLastVehicle().first, 'x');
    });

    test('a first launch killed at any point leaves storage that opens', () async {
      var killed = 0;
      for (var changes = 0; ; changes++) {
        storage = FakeStorage()..changesLeft = changes;
        final first = LocalStore(storage.open, 'sari');
        final survived = await first.watchLastVehicle().first.then((_) => true, onError: (_) => false);
        await first.close();
        storage.changesLeft = null;
        store = LocalStore(storage.open, 'sari');
        expect(await store.addReading(reading('one')), 'one', reason: 'killed after $changes changes');
        await store.close();
        if (survived) break;
        killed++;
      }
      expect(killed, greaterThan(3));
    });

    // What version 1 left behind.
    const versionOne = [
      'CREATE TABLE "local_records" ("garage_id" TEXT NOT NULL, "client_id" TEXT NOT NULL, "server_id" TEXT NULL, '
          '"vehicle_id" TEXT NOT NULL, "record_type" TEXT NOT NULL, "occurred_at" INTEGER NOT NULL, '
          '"description" TEXT NOT NULL DEFAULT \'\', "notes" TEXT NOT NULL DEFAULT \'\', "total_amount" TEXT NULL, '
          '"currency" TEXT NOT NULL DEFAULT \'\', "author_id" TEXT NULL, "version" INTEGER NULL, '
          '"entered_value" TEXT NULL, "entered_unit" TEXT NULL, "odometer_km" TEXT NULL, "sync_status" TEXT NOT NULL, '
          '"attempts" INTEGER NOT NULL DEFAULT 0, "last_error" TEXT NULL, "created_local_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("garage_id", "client_id"))',
      'CREATE INDEX local_records_timeline ON local_records (garage_id, occurred_at)',
      'CREATE TABLE "local_meta" ("name" TEXT NOT NULL, "value" TEXT NOT NULL, PRIMARY KEY ("name"))',
      "INSERT INTO local_records (garage_id, client_id, vehicle_id, record_type, occurred_at, entered_value, "
          "entered_unit, odometer_km, sync_status, attempts, created_local_at) "
          "VALUES ('$garage', 'old', 'x', 'reading', 1798527900125, '18742', 'km', '18742', 'pending', 1, 1798527900125)",
      'PRAGMA user_version = 1',
    ];

    test('an update keeps what waits, even when it is killed at any point', () async {
      var killed = 0;
      for (var changes = 0; ; changes++) {
        storage = FakeStorage()..changesLeft = changes;
        final file = storage.earlier('odometrix-sari');
        versionOne.forEach(file.execute);
        final first = LocalStore(storage.open, 'sari');
        final survived = await first.watchLastVehicle().first.then((_) => true, onError: (_) => false);
        await first.close();
        storage.changesLeft = null;
        store = LocalStore(storage.open, 'sari');
        final [kept] = await records();
        expect((kept.clientId, kept.enteredValue, kept.syncStatus), ('old', '18742', SyncStatus.pending));
        expect((kept.meterChange, kept.meterEnd), (MeterChange.none, null), reason: 'killed after $changes changes');
        await store.close();
        if (survived) break;
        killed++;
      }
      expect(killed, greaterThan(1));
      store = LocalStore(storage.open, 'sari');
      server.records = [];
      await engineFor(store).push();
      expect((await records()).single.syncStatus, SyncStatus.synced);
    });

    test('a meter change is stored, sent and read back whole', () async {
      final change = NewReading(
        clientId: 'one',
        garageId: garage,
        vehicleId: 'x',
        occurredAt: DateTime.utc(2026, 12, 29),
        value: Decimal.zero,
        unit: DistanceUnit.mi,
        km: Decimal.zero,
        change: MeterChange.replacement,
        end: Decimal.parse('30205.5'),
      );
      await store.addReading(change);
      final [waiting] = await records();
      expect((waiting.meterChange, waiting.meterEnd), (MeterChange.replacement, '30205.5'));
      expect(change.matches(waiting), isTrue);
      await engine.push();
      expect(server.readings.single, containsPair('meter_change', 'replacement'));
      expect(server.readings.single, containsPair('meter_end_value', '30205.5'));
      final [synced] = await records();
      expect((synced.meterChange, synced.meterEnd), (MeterChange.replacement, '30205.5'));
      // Another ending is another record, not the same one again.
      expect(await store.addReading(reading('one', value: '0')), isNot('one'));
    });

    test('storage flushes every commit completely', () async {
      await records();
      expect(storage.synchronous, 3, reason: 'EXTRA');
    });

    test('a failed commit throws, leaves nothing behind and works again later', () async {
      final seen = <int>[];
      final following = store.watchRecords(garage).listen((records) => seen.add(records.length));
      addTearDown(following.cancel);
      await pumpEventQueue(); // The tables exist. Only the reading fails.
      storage.full = true;
      await expectLater(store.addReading(reading('one')), throwsStateError);
      expect(storage.rows(), isEmpty);
      expect(await records(), isEmpty);
      expect(storage.opened, 2, reason: 'the failed connection is replaced');

      storage.full = false;
      await store.addReading(reading('one'));
      await pumpEventQueue();
      // The subscription from before the failure follows the new connection.
      expect(seen.last, 1);
      expect(seen, isNot(contains(2)));
    });

    test('a commit whose answer got lost counts as saved, once', () async {
      await records();
      storage.loseAnswer = true;
      expect(await store.addReading(reading('one')), 'one');
      expect(await records(), hasLength(1));
    });

    test('storage that cannot even reopen confirms nothing and recovers', () async {
      await records();
      storage
        ..full = true
        ..missing = true;
      for (var attempt = 0; attempt < 2; attempt++) {
        // Storage worked before, so this is not a browser without any.
        await expectLater(store.addReading(reading('one')), throwsStateError);
      }
      storage
        ..full = false
        ..missing = false;
      await store.addReading(reading('one'));
      expect(await records(), hasLength(1));
    });

    test('a file the page before still holds is opened a moment later', () async {
      await store.addReading(reading('one'));
      await store.close();
      storage.held = 2;
      store = LocalStore(storage.open, 'sari');
      expect(await records(), hasLength(1));
      await store.close();

      storage.held = 4;
      store = LocalStore(storage.open, 'sari');
      await expectLater(records(), throwsException, reason: 'not forever');
      expect(await records(), hasLength(1));
    });

    test('without safe storage every call says so', () async {
      storage.missing = true;
      await expectLater(store.addReading(reading('one')), throwsA(isA<StorageUnavailable>()));
      await expectLater(records(), throwsA(isA<StorageUnavailable>()));
    });

    test('trying again replaces a version that was never sent', () async {
      await store.addReading(reading('one', value: '1'));
      expect(await store.addReading(reading('one', value: '2')), 'one');
      expect((await records()).map((record) => record.enteredValue), ['2']);
    });

    test('trying again never changes a version the server may already have', () async {
      await store.addReading(reading('one', value: '1'));
      await store.beginAttempt((await records()).single);
      expect(await store.addReading(reading('one', value: '1')), 'one');
      final other = await store.addReading(reading('one', value: '2'));
      expect(other, isNot('one'));
      expect({for (final record in await records()) record.clientId: record.enteredValue}, {'one': '1', other: '2'});
    });

    test('accounts in one browser have separate databases', () async {
      final budi = LocalStore(storage.open, 'budi');
      addTearDown(budi.close);
      await store.addReading(reading('one'));
      expect(await budi.watchRecords(garage).first, isEmpty);
      expect(await budi.watchLastVehicle().first, isNull);
      expect(storage.names, ['odometrix-sari', 'odometrix-budi']);
    });
  });

  group('copies', () {
    final parked = Vehicle.fromJson({...avanza, 'photo_version': 'v1'});
    final kept = Uint8List.fromList([1, 2, 3]);

    test('a garage, its vehicles and photos survive a restart', () async {
      expect(await store.garage(), isNull);
      expect(await store.vehicles(garage), isNull);
      await store.keepGarage(Garage.fromJson(server.garage));
      await store.keepVehicles(garage, [parked, Vehicle.fromJson(vario)]);
      await store.keepPhoto('a', 'v1', kept);
      await store.close();
      store = LocalStore(storage.open, 'sari');
      expect((await store.garage())!.name, 'My garage');
      final [first, second] = (await store.vehicles(garage))!;
      expect(first.toJson(), parked.toJson());
      expect(second.archivedAt, isNotNull);
      expect(await store.photo('a', 'v1'), kept);
      expect(await store.photo('a', 'v2'), isNull);
    });

    test('an empty garage is not a missing one, and another garage is', () async {
      await store.keepVehicles(garage, []);
      expect(await store.vehicles(garage), isEmpty);
      expect(await store.vehicles('elsewhere'), isNull);
    });

    test('a replaced photo and one of a vehicle that left are dropped', () async {
      for (final id in ['a', 'gone']) {
        await store.keepPhoto(id, '$id-1', kept);
      }
      await store.keepVehicles(garage, [
        Vehicle.fromJson({...avanza, 'photo_version': 'a-1'}),
      ]);
      expect(await store.photo('gone', 'gone-1'), isNull);
      expect(await store.photo('a', 'a-1'), kept);
      await store.keepVehicles(garage, [
        Vehicle.fromJson({...avanza, 'photo_version': 'a-2'}),
      ]);
      expect(await store.photo('a', 'a-1'), isNull);
    });

    test('a copy that cannot be kept or read stops nothing', () async {
      await store.keepGarage(Garage.fromJson(server.garage));
      storage.full = true;
      await store.keepVehicles(garage, [parked]);
      await store.keepPhoto('a', 'v1', kept);
      expect(await store.vehicles(garage), isNull);
      storage.full = false;
      await store.close();
      storage.missing = true;
      store = LocalStore(storage.open, 'sari');
      await store.keepVehicles(garage, [parked]);
      expect(await store.garage(), isNull);
      expect(await store.photo('a', 'v1'), isNull);
    });

    test('a copy another version wrote differently counts as absent', () async {
      storage.plant('odometrix-sari', _version1);
      storage.plant('odometrix-budi', "$_version1 INSERT INTO local_meta VALUES ('garage', '{}'), ('vehicles', 'x');");
      final budi = LocalStore(storage.open, 'budi');
      addTearDown(budi.close);
      expect(await budi.garage(), isNull);
      expect(await budi.vehicles(garage), isNull);
    });

    test('accounts never see each other’s copies', () async {
      final budi = LocalStore(storage.open, 'budi');
      addTearDown(budi.close);
      await store.keepGarage(Garage.fromJson(server.garage));
      await store.keepVehicles(garage, [parked]);
      await store.keepPhoto('a', 'v1', kept);
      expect(await budi.garage(), isNull);
      expect(await budi.vehicles(garage), isNull);
      expect(await budi.photo('a', 'v1'), isNull);
    });

    test('saved drafts survive clearing copies and are scoped to their account and garage', () async {
      final other = LocalStore(storage.open, 'budi');
      addTearDown(other.close);
      const values = {'value': '3.'};
      await store.saveDraft(garage, 'reading', values);
      await store.clearCopies();
      expect(await store.draft(garage, 'reading'), values);
      expect(await other.draft(garage, 'reading'), isNull);
      expect(await store.draft('elsewhere', 'reading'), isNull);
      expect(await store.waiting(refused: true), isEmpty);
      await store.discardDraft(garage, 'reading');
      expect(await store.draft(garage, 'reading'), isNull);
    });

    test('clearing copies leaves only what the server lacks', () async {
      server.records = [readingRecord('theirs')];
      await engine.pull(garage);
      await store.keepGarage(Garage.fromJson(server.garage));
      await store.keepVehicles(garage, [parked]);
      await store.keepPhoto('a', 'v1', kept);
      await store.markSynced(DateTime.now());
      await store.addReading(reading('waiting'));
      await store.addReading(reading('refused'));
      await store.endAttempt((await records()).firstWhere((r) => r.clientId == 'refused'), 'invalid', refused: true);
      await store.clearCopies();
      expect((await records()).map((record) => record.clientId), unorderedEquals(['waiting', 'refused']));
      expect(storage.rows('local_photos'), isEmpty);
      expect(storage.rows('local_meta'), isEmpty);
    });

    test('a deleted vehicle takes its synced records along', () async {
      server.records = [readingRecord('one'), readingRecord('two', vehicle: 'a')];
      await engine.pull(garage);
      await store.addReading(reading('waiting'));
      await store.forgetVehicle('x');
      expect((await records()).map((record) => record.clientId), unorderedEquals(['two', 'waiting']));
    });

    test('storage from the version before keeps its records, wherever the upgrade is cut off', () async {
      var killed = 0;
      for (var changes = 0; ; changes++) {
        storage = FakeStorage()
          ..plant('odometrix-sari', _version1)
          ..changesLeft = changes;
        final first = LocalStore(storage.open, 'sari');
        final survived = await first.watchLastVehicle().first.then((_) => true, onError: (_) => false);
        await first.close();
        storage.changesLeft = null;
        store = LocalStore(storage.open, 'sari');
        final [waiting] = await records();
        expect((waiting.clientId, waiting.syncStatus, waiting.enteredValue), ('old', SyncStatus.pending, '18204'));
        await store.keepPhoto('a', 'v1', kept);
        expect(await store.photo('a', 'v1'), kept, reason: 'cut off after $changes changes');
        await store.close();
        if (survived) break;
        killed++;
      }
      expect(killed, greaterThan(1));
    });
  });

  group('syncing', () {
    test('a record is synced once the server has answered about it', () async {
      await store.addReading(reading('one', notes: 'Bandung'));
      await engine.push();
      final [record] = await records();
      expect((record.syncStatus, record.serverId, record.version), (SyncStatus.synced, 'server-one', 1));
      expect(server.readings.single, {
        'client_id': 'one',
        'vehicle_id': 'x',
        'occurred_at': '2026-12-29T07:05:00.125Z',
        'entered_value': '18742.5',
        'entered_unit': 'km',
        'meter_change': 'none',
        'notes': 'Bandung',
      });
      await engine.push();
      expect(server.readings, hasLength(1), reason: 'nothing is left to send');
    });

    test('a lost answer is repeated with the same id, even after a restart', () async {
      await store.addReading(reading('one'));
      server.lostAnswers.add('POST readings');
      await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
      expect(server.records, hasLength(1));
      final [waiting] = await records();
      expect((waiting.syncStatus, waiting.attempts), (SyncStatus.pending, 1));
      expect(waiting.lastError, 'unreachable');

      await store.close();
      store = LocalStore(storage.open, 'sari');
      await engineFor(store).push();
      final [record] = await records();
      expect((record.syncStatus, record.lastError, record.attempts), (SyncStatus.synced, null, 2));
      expect(server.readings.map((body) => body['client_id']), ['one', 'one']);
      expect(server.records, hasLength(1));
    });

    test('an answer about something else confirms nothing', () async {
      await store.addReading(reading('one'));
      for (final body in <Map<String, Object?>>[
        readingRecord('two'),
        {},
        {...readingRecord('one')}..remove('reading'),
      ]) {
        server.refusals['POST readings'] = (200, body);
        await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
        expect((await records()).single.syncStatus, SyncStatus.pending);
      }
    });

    test('a refused record steps aside, keeps its reason and waits to be asked for', () async {
      await store.addReading(reading('one'));
      await store.addReading(reading('two'));
      const refusal = {'code': 'vehicle_archived', 'detail': 'no', 'field_errors': <String, Object?>{}};
      server.refusals['POST readings'] = (409, refusal);
      await engine.push();
      final byId = {for (final record in await records()) record.clientId: record};
      expect((byId['one']!.syncStatus, byId['one']!.lastError), (SyncStatus.failed, 'vehicle_archived'));
      expect(byId['two']!.syncStatus, SyncStatus.synced);

      await engine.push();
      expect(server.readings, hasLength(2), reason: 'not sent again by itself');
      await engine.push(refusedToo: true);
      expect((await records()).map((record) => record.syncStatus), everyElement(SyncStatus.synced));
    });

    test('a server error or an unknown refusal keeps a record waiting', () async {
      await store.addReading(reading('one'));
      for (final (status, code) in [(500, 'server_error'), (403, 'csrf_failed'), (418, 'news')]) {
        server.refusals['POST readings'] = (
          status,
          {'code': code, 'detail': code, 'field_errors': <String, Object?>{}},
        );
        await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
        expect((await records()).single.syncStatus, SyncStatus.pending, reason: code);
      }
    });

    test('fetching leaves archived vehicles to those who ask, and counts them', () async {
      server
        ..vehicles = [xsr, vario]
        ..records = [readingRecord('ride'), readingRecord('sold', vehicle: 'v')];
      await engine.pull(garage);
      expect((await records()).map((record) => record.clientId), ['ride']);
      final summary = (await store.watchSummary().first)!;
      expect({for (final month in summary.months) month.vehicleId: month.records}, {'x': 1, 'v': 1});
      await engine.load(garage, 'v');
      expect((await records()).map((record) => record.clientId), unorderedEquals(['ride', 'sold']));
    });

    test('a broken second page resumes from the committed first page after restart', () async {
      server.changePages[null] = {
        'cursor': 'one',
        'more': true,
        'records': [readingRecord('first')],
      };
      server.changePages['one'] = {
        'cursor': 'two',
        'records': [readingRecord('second')],
        'files': null,
      };
      await expectLater(engine.pull(garage), throwsA(isA<ApiFailure>()));
      expect((await records()).single.clientId, 'first');
      await store.close();
      store = LocalStore(storage.open, 'sari');
      server.changePages['one']!.remove('files');
      await engineFor(store).pull(garage);
      expect(server.cursors, [null, 'one', 'one']);
      expect((await records()).map((row) => row.clientId), unorderedEquals(['first', 'second']));
    });

    test('an empty replacement spares refusals, other garages and submissions confirmed in flight', () async {
      server.records = [readingRecord('obsolete')];
      await engine.pull(garage);
      await store.mergeHistory('elsewhere', null, [
        TimelineRecord.fromJson({...readingRecord('other'), 'garage_id': 'elsewhere'}),
      ], (await store.watchSummary().first)!);
      await store.addReading(reading('refused'));
      await store.endAttempt((await store.waiting(refused: false)).single, 'invalid', refused: true);
      await store.addReading(reading('sending'));
      server.records.clear();
      server.changePages[null] = {'cursor': 'empty', 'vehicles_changed': true};
      await engine.pull(garage, refreshVehicles: () => engine.push());
      expect(await store.cursor(garage), 'empty');
      expect(
        (await records()).map((r) => (r.clientId, r.syncStatus)),
        unorderedEquals([('refused', SyncStatus.failed), ('sending', SyncStatus.synced)]),
      );
      expect((await store.watchRecords('elsewhere').first).single.clientId, 'other');
    });

    test('a failed commit retries the same page and an expired cursor replays safely', () async {
      await store.addReading(reading('pending'));
      server.changePages[null] = {
        'cursor': 'old',
        'records': [readingRecord('other')],
      };
      await engine.pull(garage);
      server.changePages['old'] = {
        'cursor': 'new',
        'removed_records': ['other', 'pending'],
      };
      storage.full = true;
      await expectLater(engine.pull(garage), throwsStateError);
      storage.full = false;
      expect(await records(), hasLength(2));
      await engine.pull(garage);
      expect(server.cursors, [null, 'old', 'old']);
      expect((await records()).single.clientId, 'pending');
      server.changePages[null] = {
        'cursor': 'rebuilt',
        'records': [readingRecord('extra')],
      };
      await engine.pull(garage);
      expect(server.cursors, [null, 'old', 'old', 'new', null]);
      expect((await records()).map((r) => r.clientId), unorderedEquals(['pending', 'extra']));
    });

    test('an answer lost after commit resumes from the stored cursor with one copy', () async {
      await store.cursor(garage);
      server.records = [readingRecord('theirs')];
      storage.loseAnswer = true;
      await expectLater(engine.pull(garage), throwsA(anything));
      await store.close();
      store = LocalStore(storage.open, 'sari');
      server.changePages['page-1'] = {'cursor': 'page-1', 'records': <Map<String, Object?>>[]};
      await engineFor(store).pull(garage);
      expect(server.cursors, [null, 'page-1']);
      expect((await records()).single.clientId, 'theirs');
    });

    test('a stale history response cannot resurrect a deletion or overwrite counts', () async {
      server.records = [readingRecord('other')];
      await engine.pull(garage);
      final earlier = (await store.watchSummary().first)!;
      server.records = [];
      server.changePages['page-1'] = {
        'removed_records': ['other'],
      };
      await engine.pull(garage);
      expect(
        await store.mergeHistory(garage, 'page-1', [TimelineRecord.fromJson(readingRecord('other'))], earlier),
        isFalse,
      );
      expect(await records(), isEmpty);
      expect((await store.watchSummary().first)!.months, isEmpty);
    });

    test('a foreign garage or a non-advancing page cannot move the cursor', () async {
      await engine.pull(garage);
      for (final invalid in [
        {'garage_id': 'elsewhere'},
        {
          'records': [
            {...readingRecord('other'), 'garage_id': 'elsewhere'},
          ],
        },
        {'cursor': 'page-1', 'more': true},
      ]) {
        server.changePages['page-1'] = invalid;
        await expectLater(engine.pull(garage), throwsA(isA<ApiFailure>()));
        expect(await store.cursor(garage), 'page-1');
        expect(await records(), isEmpty);
      }
    });

    test('a fetch that fails halfway changes nothing', () async {
      server.records = [readingRecord('one')];
      await engine.pull(garage);
      server
        ..records = [readingRecord('one'), readingRecord('two')]
        ..recordsReachable = false;
      await expectLater(engine.pull(garage), throwsA(isA<ApiFailure>()));
      expect(await records(), hasLength(1));
      expect((await store.watchSummary().first)!.months.single.records, 1);
    });

    test('fetching adds and updates, and leaves waiting records alone', () async {
      await store.addReading(reading('mine', value: '5'));
      server.records = [
        readingRecord('mine', value: '9.0'),
        readingRecord('theirs', unit: 'mi', value: '1.0', km: '1.6'),
      ];
      await engine.pull(garage);
      final byId = {for (final record in await records()) record.clientId: record};
      expect((byId['mine']!.syncStatus, byId['mine']!.enteredValue), (SyncStatus.pending, '5'));
      expect((byId['theirs']!.enteredValue, byId['theirs']!.odometerKm), ('1', '1.6'));
      expect(byId['theirs']!.syncStatus, SyncStatus.synced);

      server.records = [
        {...readingRecord('theirs', value: '2.0'), 'version': 2},
      ];
      await engine.pull(garage);
      final after = {for (final record in await records()) record.clientId: record};
      expect(after.keys, unorderedEquals(['mine', 'theirs']));
      expect((after['theirs']!.enteredValue, after['theirs']!.version), ('2', 2));
    });
  });
}
