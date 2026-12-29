import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/api_failure.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/sync/record_api.dart';
import 'package:odometrix/core/sync/sync_engine.dart';

import 'support.dart';

const garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';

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

  setUp(() {
    storage = FakeStorage();
    store = LocalStore(storage.open, 'sari');
    addTearDown(() => store.close());
    server = FakeServer(signedIn: true);
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
      ..httpClientAdapter = server;
    engine = SyncEngine(store, RecordApi(OdometrixApi(dio), dio));
  });

  Future<List<LocalRecord>> records() => store.watchRecords(garage).first;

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
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
        ..httpClientAdapter = server;
      await SyncEngine(store, RecordApi(OdometrixApi(dio), dio)).push();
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
