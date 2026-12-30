import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/api_failure.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show AttachmentKind, ChangePage;
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/sync/sync_engine.dart';

import 'support.dart';

const garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';

NewReading reading(String id, {String value = '5'}) => NewReading(
  clientId: id,
  garageId: garage,
  vehicleId: 'x',
  occurredAt: DateTime.utc(2026, 12, 29, 7, 5),
  value: Decimal.parse(value),
  unit: DistanceUnit.km,
  km: Decimal.parse(value),
);

/// A PDF of exactly [size] bytes, different from every other name's.
NewFile pdf(String name, {int size = 100}) => NewFile(
  name: name,
  kind: AttachmentKind.pdf,
  bytes: Uint8List.fromList(ascii.encode('%PDF-1.7 $name'.padRight(size, '.'))),
);

/// What this device promises about files, and what a sync pass does with them. No screens here.
void main() {
  late FakeStorage storage;
  late LocalStore store;
  late AttachmentStore files;
  late FakeServer server;
  late SyncEngine engine;
  late Dio dio;

  void open() {
    store = LocalStore(storage.open, 'sari');
    files = AttachmentStore(store, storage.openFiles('sari'), budget: 250);
    dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
      ..httpClientAdapter = server;
    engine = syncEngine(store, storage, dio, attachments: files);
  }

  Future<void> restart() async {
    await store.close();
    open();
  }

  setUp(() {
    storage = FakeStorage();
    server = FakeServer(signedIn: true);
    open();
    addTearDown(() => store.close());
  });

  Future<List<LocalAttachment>> all() => files.watch(garage).first;
  Future<Map<String, LocalAttachment>> byName() async => {for (final file in await all()) file.name: file};
  Future<void> add(NewFile file, {String? record}) =>
      files.add(file, garageId: garage, vehicleId: 'x', recordClientId: record);
  (int, Map<String, Object?>) refusal(int status, String code) =>
      (status, {'code': code, 'detail': '', 'field_errors': <String, Object?>{}});

  test('editing keeps unsent receipts and only a confirmed local discard removes them', () async {
    final file = pdf('one.pdf');
    await files.addReading(reading('one'), [file]);
    final original = (await store.waiting(refused: false)).single;
    final edited = reading('one', value: '10').correct(original);
    expect(await store.correctUnsent(original, edited), isTrue);
    expect(await files.dropRecord(original), isFalse);
    await restart();
    expect(await files.read((await all()).single), file.bytes);
    expect(await files.dropRecord(edited), isTrue);
    expect(await all(), isEmpty);
    expect(storage.allFiles, isEmpty);
    expect(storage.rows(), isEmpty);
  });

  group('Undo capture', () {
    final entry = reading('one');
    final a = pdf('one.pdf'), b = pdf('two.pdf');
    final ids = {a.clientId, b.clientId};

    test('cancels the queue before a replay can start, including both files', () async {
      await files.addRecord(entry, [a, b]);
      final selected = (await store.waiting(refused: false)).single;
      await engine.undo(entry, 'one', ids);
      expect(await store.beginAttempt(selected), isNull);
      await restart();
      await engine.push();
      expect(server.requests, isEmpty);
      expect(storage.rows(), isEmpty);
      expect(await all(), isEmpty);
      expect(storage.allFiles, isEmpty);
    });

    test('an earlier lost creation reply requires online removal and the same client ID', () async {
      await files.addRecord(entry, [a, b]);
      server.lostAnswers.add('POST readings');
      await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
      expect(server.records, hasLength(1));
      server.reachable = false;
      await expectLater(engine.undo(entry, 'one', ids), throwsA(isA<ApiFailure>()));
      expect(await all(), hasLength(2));
      expect(storage.rows(), hasLength(1));
      server.reachable = true;
      await engine.undo(entry, 'one', ids);
      expect(server.readings.map((r) => r['client_id']), ['one', 'one']);
      expect(server.records, isEmpty);
      expect(storage.rows(), isEmpty);
      expect(storage.allFiles, isEmpty);
    });

    for (final method in ['POST', 'PUT']) {
      test('late $method reply and a pre-removal page cannot restore the capture', () async {
        await files.addRecord(entry, [a, b]);
        final sent = Completer<void>(), release = Completer<void>();
        dio.interceptors.add(
          InterceptorsWrapper(
            onResponse: (response, handler) async {
              if (!sent.isCompleted && response.requestOptions.method == method) {
                sent.complete();
                await release.future;
              }
              handler.next(response);
            },
          ),
        );
        final pass = engine.push();
        await sent.future;
        final stale = ChangePage.fromJson({
          'garage_id': garage,
          'cursor': 'old',
          'more': false,
          'vehicles_changed': false,
          'reminders_changed': false,
          'records': server.records,
          'removed_records': <String>[],
          'files': {'attachments': server.attachments, 'removed': <String>[]},
        });
        await engine.undo(entry, 'one', ids);
        release.complete();
        await pass;
        expect(server.uploads, hasLength(method == 'PUT' ? 1 : 0));
        await restart();
        expect(await files.applyPages([stale], null, null), isTrue);
        expect(await all(), isEmpty);
        expect(storage.rows(), isEmpty);
        expect(storage.allFiles, isEmpty);
        expect(server.records, isEmpty);
      });
    }

    test('a lost removal answer retries exactly the same version', () async {
      await files.addRecord(entry, [a, b]);
      await engine.push();
      final attempts = <Uri>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'DELETE') {
              attempts.add(options.uri);
              if (attempts.length == 2) {
                return handler.resolve(Response<void>(requestOptions: options, statusCode: 204));
              }
            }
            handler.next(options);
          },
          onResponse: (response, handler) {
            final request = response.requestOptions;
            if (request.method == 'DELETE') {
              return handler.reject(DioException.connectionError(requestOptions: request, reason: 'lost'));
            }
            handler.next(response);
          },
        ),
      );
      await engine.undo(entry, 'one', ids);
      expect((await store.pendingWork()).isEmpty, isTrue);
      await files.clearCopies();
      expect(await store.read((db) => LocalStore.undone(db, garage)), contains('one'));
      expect(attempts, hasLength(2));
      expect(attempts.first, attempts.last);
      expect(attempts.first.queryParameters['version'], '1');
      expect(storage.rows(), isEmpty);
      expect(await all(), isEmpty);
      expect(server.records, isEmpty);
    });

    for (final retry in [false, true]) {
      test('a refused Undo keeps receipts after a later deletion (retry $retry)', () async {
        var attempts = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (options.method == 'DELETE' && ++attempts == 1 && retry) {
                return handler.reject(DioException.connectionError(requestOptions: options, reason: 'offline'));
              }
              handler.next(options);
            },
          ),
        );
        await files.addRecord(entry, [a, b]);
        server.attachmentsReachable = false;
        await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
        server.records.single['version'] = 2;
        await expectLater(engine.undo(entry, 'one', ids), throwsA(isA<ApiFailure>()));
        expect(attempts, retry ? 2 : 1);
        server.records.clear();
        server.removedRecords.add('one');
        await engine.pull(garage);
        expect(storage.rows(), isEmpty);
        expect(await all(), hasLength(2));
        expect(storage.allFiles, hasLength(2));
      });
    }

    test('unconfirmed deletion keeps pending files until the feed proves removal', () async {
      await files.addRecord(entry, [a, b]);
      server.attachmentsReachable = false;
      await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
      server.recordsReachable = false;
      await expectLater(engine.undo(entry, 'one', ids), throwsA(isA<ApiFailure>()));
      expect(storage.rows(), hasLength(1));
      expect(await all(), hasLength(2));
      await restart();
      server.recordsReachable = true;
      server.records.clear();
      server.removedRecords.add('one');
      await engine.pull(garage);
      expect(storage.rows(), isEmpty);
      expect(await all(), isEmpty);
      expect(storage.allFiles, isEmpty);
    });
  });

  test('failed cache clear, restart, retry and export keep every unconfirmed byte', () async {
    await files.addReading(reading('sent'), [pdf('sent.pdf')]);
    await engine.push();
    final receipt = pdf('mine.pdf');
    await files.addReading(reading('mine'), [receipt]);
    await store.saveDraft(garage, 'fuel', {'amount': '4.'});
    await store.preserveCorrection((await store.waiting(refused: true)).single);
    storage.full = true;
    await expectLater(files.clearCopies(), throwsStateError);
    storage.full = false;
    await restart();
    await files.clearCopies();
    await restart();
    expect(storage.rows().single['client_id'], 'mine');
    expect(storage.allFiles.single, receipt.bytes);
    final work = await store.pendingWork();
    expect(work.files.single.name, 'mine.pdf');
    expect(work.drafts, hasLength(2));
    final export = jsonDecode(utf8.decode(await files.exportWork(work))) as Map;
    expect((export['records'] as List).single['clientId'], 'mine');
    expect(base64Decode((export['files'] as List).single['base64'] as String), receipt.bytes);
    expect(export['drafts'], hasLength(2));
    storage.files['sari']!.clear();
    await expectLater(files.exportWork(work), throwsStateError);
  });

  test('discard cannot delete a newer draft or newly queued file', () async {
    await store.saveDraft(garage, 'fuel', {'amount': '4.'});
    final reviewed = await store.pendingWork();
    await store.saveDraft(garage, 'fuel', {'amount': '4.5'});
    await add(pdf('late.pdf'));
    expect(await files.clearCopies(discard: reviewed), isFalse);
    expect(await store.draft(garage, 'fuel'), {'amount': '4.5'});
    expect(storage.allFiles, hasLength(1));
    expect(await files.clearCopies(discard: await store.pendingWork()), isTrue);
    expect(storage.allFiles, isEmpty);
    expect((await store.pendingWork()).isEmpty, isTrue);
  });

  test('persistent quota pressure reclaims thumbnails and history but keeps drafts and pending bytes', () async {
    await store.addReading(reading('sent'));
    await engine.push();
    await engine.pull(garage);
    await store.keepPhoto('x', 'v', Uint8List(40));
    await store.saveDraft(garage, 'reading', {'value': '4.'});
    final mine = pdf('mine.pdf');
    await files.addReading(reading('mine'), [mine]);
    storage.room = mine.bytes.length;
    await expectLater(add(pdf('extra.pdf')), throwsStateError);
    expect(storage.rows('local_photos'), isEmpty);
    expect(storage.rows().single['client_id'], 'mine');
    expect(await store.cursor(garage), isNull);
    expect(await store.draft(garage, 'reading'), {'value': '4.'});
    expect(storage.allFiles.single, mine.bytes);
  });

  group('saving', () {
    test('a reading and its files are stored together and survive a restart', () async {
      final nota = pdf('nota.pdf'), faktur = pdf('faktur.pdf', size: 300);
      expect(await files.addReading(reading('one'), [nota, faktur]), 'one');
      await restart();
      final stored = await byName();
      expect(stored.keys, unorderedEquals(['nota.pdf', 'faktur.pdf']));
      for (final file in [nota, faktur]) {
        final row = stored[file.name]!;
        expect((row.clientId, row.recordClientId, row.vehicleId), (file.clientId, 'one', 'x'));
        expect((row.syncStatus, row.attempts, row.kind, row.size), (SyncStatus.pending, 0, 'pdf', file.bytes.length));
        expect(await files.read(row), file.bytes);
      }
      // The bytes are nowhere near the database.
      expect(storage.rows('local_attachments').expand((row) => row.values), isNot(contains(isA<Uint8List>())));
    });

    test('when one file does not fit, neither the reading nor any file is stored', () async {
      storage.room = 150;
      final both = [pdf('a.pdf'), pdf('b.pdf')];
      await expectLater(files.addReading(reading('one'), both), throwsStateError);
      expect(storage.rows(), isEmpty);
      expect(await all(), isEmpty);
      expect(storage.allFiles, isEmpty, reason: 'the file that did fit is cleaned up');

      storage.room = null;
      await files.addReading(reading('one'), both);
      expect(await all(), hasLength(2));
    });

    test('rapid input exports the latest draft and cannot recreate it after Save', () async {
      const id = 'x:reading';
      final typing = Future.wait([
        for (var i = 1; i <= 50; i++) store.saveDraft(garage, id, {'reading': '$i'}),
      ]);
      final work = await store.pendingWork();
      await typing;
      expect(jsonDecode(work.drafts.single.value), {'reading': '50'});
      final last = store.saveDraft(garage, id, {'reading': '5'});
      await files.addRecord(reading('one'), [pdf('one.pdf')], draftId: id);
      await last;
      await restart();
      expect(await store.draft(garage, id), isNull);
      expect((await store.pendingWork()).files.single.name, 'one.pdf');
    });

    test('a failed save keeps the draft and a committed retry clears only its own draft', () async {
      const id = 'x:reading', values = {'clientId': 'one', 'reading': '5'};
      await store.saveDraft(garage, id, values);
      await store.saveDraft(garage, 'x:note', {'notes': 'other'});
      final file = pdf('a.pdf');
      storage.full = true;
      await expectLater(files.addRecord(reading('one'), [file], draftId: id), throwsStateError);
      storage.full = false;
      await restart();
      expect(await store.draft(garage, id), values);
      expect(storage.rows(), isEmpty);
      storage.loseAnswer = true;
      expect(await files.addRecord(reading('one'), [file], draftId: id), 'one');
      await restart();
      expect(await store.draft(garage, id), isNull);
      expect(await store.draft(garage, 'x:note'), {'notes': 'other'});
      expect(await all(), hasLength(1));
      expect(storage.rows(), hasLength(1));
    });

    test('a failed commit leaves no file behind', () async {
      await all();
      storage.full = true;
      await expectLater(files.addReading(reading('one'), [pdf('a.pdf')]), throwsStateError);
      await expectLater(add(pdf('b.pdf')), throwsStateError);
      expect(storage.allFiles, isEmpty);
      storage.full = false;
      expect(await all(), isEmpty);
    });

    test('a commit whose answer got lost counts as saved, with each file once', () async {
      await all();
      final file = pdf('a.pdf');
      storage.loseAnswer = true;
      expect(await files.addReading(reading('one'), [file]), 'one');
      storage.loseAnswer = true;
      final document = pdf('b.pdf');
      await add(document);
      await add(document);
      expect((await byName()).keys, unorderedEquals(['a.pdf', 'b.pdf']));
      expect(storage.allFiles, hasLength(2));
      expect(await files.read((await byName())['a.pdf']!), file.bytes);
    });

    test('trying again with other files makes those the whole list', () async {
      final a = pdf('a.pdf'), b = pdf('b.pdf'), c = pdf('c.pdf');
      await files.addReading(reading('one'), [a, b]);
      expect(await files.addReading(reading('one'), [b, c]), 'one');
      expect((await byName()).keys, unorderedEquals(['b.pdf', 'c.pdf']));
      expect(storage.allFiles, hasLength(2));
    });

    test('a corrected reading gets files of its own when the first may be on its way', () async {
      final file = pdf('a.pdf');
      await files.addReading(reading('one'), [file]);
      await engine.push();
      final other = await files.addReading(reading('one', value: '6'), [file]);
      expect(other, isNot('one'));
      final rows = await all();
      expect({for (final row in rows) row.recordClientId}, {'one', other});
      expect({for (final row in rows) row.clientId}, hasLength(2));
      for (final row in rows) {
        expect(await files.read(row), file.bytes);
      }
    });

    test('copies of synced files make room, waiting ones never do', () async {
      await add(pdf('synced.pdf'));
      await engine.push();
      await add(pdf('waiting.pdf'));
      storage.room = 200;
      await add(pdf('new.pdf'));
      final rows = await byName();
      expect(rows['synced.pdf']!.file, isNull);
      expect(await files.read(rows['waiting.pdf']!), isNotNull);
      expect(await files.read(rows['new.pdf']!), isNotNull);

      await expectLater(add(pdf('more.pdf')), throwsStateError);
      final after = await byName();
      expect(after.keys, unorderedEquals(['synced.pdf', 'waiting.pdf', 'new.pdf']));
      expect(await files.read(after['waiting.pdf']!), isNotNull);
      expect(await files.read(after['new.pdf']!), isNotNull);
    });

    test('files a crash left behind go later, and none that is in use', () async {
      await add(pdf('a.pdf'));
      await storage.openFiles('sari').write('orphan', pdf('x').bytes);
      await files.sweep();
      expect(storage.allFiles, hasLength(2), reason: 'another tab may be about to use it');
      storage.fileAge = const Duration(hours: 2);
      await files.sweep();
      expect(storage.allFiles, hasLength(1));
      expect(await files.read((await all()).single), isNotNull);
    });

    test('accounts in one browser share no files', () async {
      await add(pdf('a.pdf'));
      final other = LocalStore(storage.open, 'budi');
      addTearDown(other.close);
      final theirs = AttachmentStore(other, storage.openFiles('budi'), budget: 250);
      expect(await theirs.watch(garage).first, isEmpty);
      storage.fileAge = const Duration(days: 1);
      await theirs.sweep();
      expect(storage.allFiles, hasLength(1));
    });

    test('storage from before attachments opens with its waiting reading', () async {
      await store.addReading(reading('old'));
      await store.close();
      final file = storage.databases['odometrix-sari']!;
      void goBack() => file
        ..execute('DROP TABLE local_attachments')
        ..execute('ALTER TABLE local_records DROP COLUMN maintenance_json')
        ..execute('ALTER TABLE local_records DROP COLUMN expense_json')
        ..execute('ALTER TABLE local_records DROP COLUMN fuel_json')
        ..execute('ALTER TABLE local_records DROP COLUMN charging_json')
        ..execute('ALTER TABLE local_records DROP COLUMN note_json')
        ..execute('ALTER TABLE local_records DROP COLUMN completes_json')
        ..execute('ALTER TABLE local_records DROP COLUMN last_error_fields')
        ..execute('PRAGMA user_version = 3');
      goBack();
      // Killed at every step of the change in turn, then opened again.
      for (var changes = 0; ; changes++) {
        storage.changesLeft = changes;
        final killed = LocalStore(storage.open, 'sari');
        final survived = await killed.watchLastVehicle().first.then((_) => true, onError: (_) => false);
        await killed.close();
        storage.changesLeft = null;
        open();
        await add(pdf('a.pdf'));
        expect((await store.watchRecords(garage).first).single.clientId, 'old');
        expect(await all(), hasLength(1));
        await store.close();
        if (survived) break;
        goBack();
      }
      expect(file.userVersion, 11);
    });
  });

  group('syncing', () {
    test('files go out after their record, and each becomes a copy', () async {
      final file = pdf('nota.pdf');
      await files.addReading(reading('one'), [file]);
      await add(pdf('stnk.pdf'));
      await engine.push();
      expect(
        server.requests.where((request) => !request.startsWith('GET')).map((request) => request.split(' ').first),
        ['POST', 'PUT', 'PUT'],
      );
      expect(server.uploads.map((upload) => upload.fields), [
        {'vehicle_id': 'x', 'record_client_id': 'one'},
        {'vehicle_id': 'x'},
      ]);
      expect(server.contents[file.clientId], file.bytes);
      for (final row in await all()) {
        expect((row.syncStatus, row.lastError), (SyncStatus.synced, null));
        expect(await files.read(row), isNotNull);
      }
      await engine.push();
      expect(server.uploads, hasLength(2), reason: 'nothing is left to send');
    });

    test('a lost answer is repeated with the same id after a restart, and stores one file', () async {
      final file = pdf('nota.pdf');
      await add(file);
      server.lostAnswers.add('PUT attachment');
      await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
      expect(server.contents, hasLength(1));
      expect((await all()).single.syncStatus, SyncStatus.pending);

      await restart();
      await engine.push();
      expect((await all()).single.syncStatus, SyncStatus.synced);
      expect(server.uploads.map((upload) => upload.id), [file.clientId, file.clientId]);
      expect(server.attachments, hasLength(1));
      expect(server.contents.values.single, file.bytes);
    });

    test('files of a record the server refused wait with it', () async {
      server.refusals['POST readings'] = refusal(409, 'vehicle_archived');
      await files.addReading(reading('one'), [pdf('nota.pdf')]);
      await add(pdf('stnk.pdf'));
      await engine.push();
      final rows = await byName();
      expect((rows['nota.pdf']!.syncStatus, rows['nota.pdf']!.attempts), (SyncStatus.pending, 0));
      expect(rows['stnk.pdf']!.syncStatus, SyncStatus.synced);
      await engine.push(refusedToo: true);
      expect((await byName())['nota.pdf']!.syncStatus, SyncStatus.synced);
    });

    test('a refused file steps aside and one the server fails on lets the next pass', () async {
      for (final (status, code, after) in [
        (413, 'file_too_large', SyncStatus.failed),
        (400, 'unsupported_file', SyncStatus.failed),
        (500, 'server_error', SyncStatus.pending),
      ]) {
        final first = pdf('$code-first.pdf'), second = pdf('$code-second.pdf');
        await add(first);
        await add(second);
        server.refusals['PUT attachment'] = refusal(status, code);
        final pass = engine.push();
        await (code == 'server_error' ? expectLater(pass, throwsA(isA<ApiFailure>())) : pass);
        final rows = await byName();
        expect((rows[first.name]!.syncStatus, rows[first.name]!.lastError), (after, code));
        expect(rows[second.name]!.syncStatus, SyncStatus.synced, reason: code);
        expect(await files.read(rows[first.name]!), first.bytes);
      }
    });

    test('a proxy that refuses the size is a refusal, not an outage', () async {
      await add(pdf('a.pdf'));
      server.refusals['PUT attachment'] = (413, {'html': 'nginx'});
      await engine.push();
      expect((await all()).single.lastError, 'file_too_large');
    });

    test('a file whose bytes are gone says so instead of blocking the rest', () async {
      await add(pdf('a.pdf'));
      await add(pdf('b.pdf'));
      storage.files['sari']!.remove((await byName())['a.pdf']!.file);
      await engine.push();
      final rows = await byName();
      expect((rows['a.pdf']!.syncStatus, rows['a.pdf']!.lastError), (SyncStatus.failed, SyncEngine.fileMissing));
      expect(rows['b.pdf']!.syncStatus, SyncStatus.synced);
    });

    test('copies stay within the budget, those opened longest ago go first', () async {
      for (final name in ['a.pdf', 'b.pdf']) {
        await add(pdf(name));
        await engine.push();
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      await files.read((await byName())['a.pdf']!, opened: true);
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await add(pdf('waiting.pdf', size: 900));
      await files.keep((await byName())['a.pdf']!, pdf('a.pdf').bytes);
      expect((await byName())['b.pdf']!.file, isNotNull, reason: 'what waits does not count');

      server.attachments = [...server.attachments, attachment('theirs', 'c.pdf', size: 100)];
      await engine.pull(garage);
      await files.keep((await byName())['c.pdf']!, pdf('c.pdf').bytes);
      final rows = await byName();
      expect(rows['b.pdf']!.file, isNull);
      expect(await files.read(rows['a.pdf']!), isNotNull);
      expect(await files.read(rows['c.pdf']!), isNotNull);
      expect(await files.read(rows['waiting.pdf']!), hasLength(900));
      expect(storage.allFiles, hasLength(3));
    });

    test('an expired cursor replaces history only after the last page and keeps work for retry', () async {
      final cached = pdf('old.pdf'), pending = pdf('waiting.pdf', size: 400);
      await add(cached);
      await engine.push();
      server.records = [readingRecord('stale'), readingRecord('deleted')];
      await engine.pull(garage);
      await files.addReading(reading('queued'), [pending]);
      final draft = {'notes': 'unfinished', 'value': '12.'};
      await store.saveDraft(garage, 'reading', draft);
      final original = (await byName())[pending.name]!;
      final summary = await store.watchSummary().first;

      Future<void> checkWork() async {
        expect(await store.draft(garage, 'reading'), draft);
        final row = (await byName())[pending.name]!;
        expect(row, original);
        expect(await files.read(row), pending.bytes);
        expect((await store.waiting(refused: true)).single.clientId, 'queued');
      }

      Future<Iterable<String>> ids() async => (await store.watchRecords(garage).first).map((r) => r.clientId);
      server.records = [readingRecord('fresh')];
      server.changePages[null] = {
        'cursor': 'middle',
        'more': true,
        'records': [readingRecord('deleted'), readingRecord('fresh')],
        'files': {
          'attachments': <Map<String, Object?>>[],
          'removed': [cached.clientId, pending.clientId],
        },
      };
      // Even a second expiry midway through a rebuild must leave the old view intact.
      await expectLater(engine.pull(garage), throwsA(isA<ApiFailure>()));
      await restart();
      await checkWork();
      expect(await ids(), unorderedEquals(['stale', 'deleted', 'queued']));
      expect(await store.cursor(garage), 'page-1');
      expect((await store.watchSummary().first)!.toJson(), summary!.toJson());
      expect(await files.read((await byName())[cached.name]!), cached.bytes);

      server.changePages['middle'] = {
        'cursor': 'done',
        'removed_records': ['deleted', 'queued'],
        'files': {'attachments': <Map<String, Object?>>[], 'removed': <String>[]},
      };
      storage.full = true;
      await expectLater(engine.pull(garage), throwsStateError);
      storage.full = false;
      await restart();
      await checkWork();
      expect(await ids(), unorderedEquals(['stale', 'deleted', 'queued']));
      expect(await store.cursor(garage), 'page-1');
      expect(storage.allFiles, hasLength(2));

      await engine.pull(garage);
      await restart();
      await checkWork();
      expect(await ids(), unorderedEquals(['fresh', 'queued']));
      expect(await store.cursor(garage), 'done');
      expect((await store.watchSummary().first)!.months.single.records, 1);
      expect(storage.allFiles.single, pending.bytes);
      expect(server.cursors, [
        null,
        for (var i = 0; i < 3; i++) ...['page-1', null, 'middle'],
      ]);

      server.lostAnswers.add('POST readings');
      await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
      await restart();
      await engine.push();
      await engine.push();
      server.changePages['done'] = {'cursor': 'caught-up'};
      await engine.pull(garage);
      expect(server.cursors.last, 'done');
      expect(server.readings.map((body) => body['client_id']), ['queued', 'queued']);
      expect(server.records.map((r) => r['client_id']), unorderedEquals(['fresh', 'queued']));
      expect(
        server.uploads.where((upload) => upload.id == pending.clientId).single.fields['record_client_id'],
        'queued',
      );
      expect(await ids(), unorderedEquals(['fresh', 'queued']));
      expect(await store.draft(garage, 'reading'), draft);
    });

    test('a page commits records, files and its cursor together before deleting cached bytes', () async {
      final saved = pdf('saved.pdf'), waiting = pdf('waiting.pdf');
      await add(saved);
      await engine.push();
      await add(waiting);
      server.changePages[null] = {
        'cursor': 'next',
        'records': [readingRecord('theirs')],
        'files': {
          'attachments': <Map<String, Object?>>[],
          'removed': [saved.clientId, waiting.clientId],
        },
      };
      storage.full = true;
      await expectLater(engine.pull(garage), throwsStateError);
      await restart();
      storage.full = false;
      expect(await store.cursor(garage), isNull);
      expect(storage.rows(), isEmpty);
      expect(storage.allFiles, hasLength(2));
      await engine.pull(garage);
      expect(await store.cursor(garage), 'next');
      expect(storage.rows().single['client_id'], 'theirs');
      expect(storage.allFiles.single, waiting.bytes);
      expect((await all()).single.clientId, waiting.clientId);
    });

    test('fetching adds and removes what the server names, and nothing else', () async {
      await add(pdf('mine.pdf'));
      await engine.push();
      final waiting = pdf('waiting.pdf');
      await add(waiting);
      server.attachments = [attachment('theirs', 'theirs.pdf', record: 'one')];
      await engine.pull(garage);
      expect((await byName()).keys, unorderedEquals(['mine.pdf', 'waiting.pdf', 'theirs.pdf']));
      expect((await byName())['theirs.pdf']!.file, isNull);

      server.removedAttachments.add((await byName())['mine.pdf']!.clientId);
      await engine.pull(garage);
      expect((await byName()).keys, unorderedEquals(['waiting.pdf', 'theirs.pdf']));
      expect(storage.allFiles.single, waiting.bytes);
    });
  });

  group('removing', () {
    test('a file that was never sent goes at once', () async {
      await add(pdf('a.pdf'));
      expect(await files.discard((await all()).single), isTrue);
      expect(await all(), isEmpty);
      expect(storage.allFiles, isEmpty);
    });

    test('a file the server may have is not forgotten without asking', () async {
      await add(pdf('a.pdf'));
      final row = (await all()).single;
      await files.beginAttempt(row);
      expect(await files.discard(row), isFalse);
      expect(await all(), hasLength(1));
    });

    test('an upload that finds its file removed elsewhere gives up', () async {
      await add(pdf('a.pdf'));
      server.removedAttachments.add((await all()).single.clientId);
      await engine.push();
      expect(await all(), isEmpty);
      expect(storage.allFiles, isEmpty);
    });

    test('answers that were on their way do not bring a removed file back', () async {
      await add(pdf('a.pdf'));
      final row = (await all()).single;
      await files.beginAttempt(row);
      await files.drop(row);
      server.attachments = [attachment(row.clientId, 'a.pdf')];
      await engine.pull(garage);
      expect(await all(), isEmpty);
    });

    test('deleting a vehicle drops its files and no others', () async {
      await add(pdf('a.pdf'));
      await files.add(pdf('b.pdf'), garageId: garage, vehicleId: 'other');
      await files.dropVehicle('x');
      expect((await all()).single.name, 'b.pdf');
      expect(storage.allFiles, hasLength(1));
    });
  });

  test('only what the server takes counts as usable', () {
    Uint8List bytes(List<int> start) => Uint8List.fromList([...start, ...List.filled(40, 1)]);
    expect(NewFile.kindOf(smallPdf), AttachmentKind.pdf);
    expect(NewFile.kindOf(bytes([0xef, 0xbb, 0xbf, 10, ...ascii.encode('%PDF-')])), AttachmentKind.pdf);
    expect(NewFile.kindOf(smallPhoto), AttachmentKind.image);
    expect(NewFile.kindOf(bytes([0xff, 0xd8, 0xff, 0xe0])), AttachmentKind.image);
    expect(NewFile.kindOf(bytes(ascii.encode('RIFF1234WEBP'))), AttachmentKind.image);
    for (final other in ['<html>%PDF-1.7', 'GIF89a', 'PK', 'RIFF1234WAVE', '', '    ']) {
      expect(NewFile.kindOf(Uint8List.fromList(ascii.encode(other))), isNull, reason: other);
    }
  });
}
