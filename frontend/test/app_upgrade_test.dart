import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show OpeningDetails, QueryExecutor, QueryExecutorUser, QueryInterceptor, ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/sync/sync_engine.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support.dart';

const _garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
const _account = 'odometrix-3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';

/// A category only a later version has.
const _later = '{"category":"teleport"}';

NewReading _reading(String id) => NewReading(
  clientId: id,
  garageId: _garage,
  vehicleId: 'x',
  occurredAt: DateTime.utc(2026, 12, 29, 7, 5),
  value: Decimal.parse('18742'),
  unit: DistanceUnit.km,
  km: Decimal.parse('18742'),
);

NewFile _photo() => NewFile(
  name: 'nota.jpg',
  kind: AttachmentKind.image,
  bytes: Uint8List.fromList([0xff, 0xd8, 0xff, ...utf8.encode('receipt')]),
);

/// Pending work across versions of the app: an older one that opens newer storage, and entries that
/// this version cannot read.
void main() {
  late FakeStorage storage;
  late FakeServer server;
  late LocalStore store;
  late AttachmentStore files;
  late SyncEngine engine;

  void open() {
    store = LocalStore(storage.open, 'sari');
    files = AttachmentStore(store, storage.openFiles('sari'), budget: 1 << 20);
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
      ..httpClientAdapter = server;
    engine = syncEngine(store, storage, dio, attachments: files);
  }

  sqlite.Database database() => storage.databases['odometrix-sari']!;

  setUp(() {
    storage = FakeStorage();
    server = FakeServer(signedIn: true);
    open();
    addTearDown(() => store.close());
  });

  Future<List<LocalRecord>> waiting() => store.waiting(refused: true);

  test('an older app that noted its own version on newer storage strands nothing', () async {
    await files.addReading(_reading('one'), [_photo()]);
    await store.close();
    // Every release up to schema 11 did this when it opened storage from after it.
    for (var older = 2; older < 11; older++) {
      database().execute('PRAGMA user_version = $older');
      open();
      expect((await waiting()).single.clientId, 'one', reason: 'noted as $older');
      await store.close();
    }
    open();
    await engine.push();
    expect((server.records.length, server.attachments.length), (1, 1));
  });

  test('storage from a newer app is refused and left exactly as it is', () async {
    await files.addReading(_reading('one'), [_photo()]);
    await store.close();
    database()
      ..execute('ALTER TABLE local_records ADD COLUMN later TEXT NULL')
      ..execute("UPDATE local_records SET later = 'kept'")
      ..execute('PRAGMA user_version = 12');
    open();
    await expectLater(
      store.waiting(refused: true),
      throwsA(isA<OtherAppVersion>().having((error) => (error.stored, error.known), 'versions', (12, 11))),
    );
    expect(database().userVersion, 12);
    expect(storage.rows().single['later'], 'kept');
  });

  test('a window of the older app that holds the storage open keeps the newer one out until it closes', () async {
    await files.addReading(_reading('one'), [_photo()]);
    await store.close();
    database().execute('PRAGMA user_version = 10');
    // Drift's shared worker runs no migration for whoever comes second.
    var held = true;
    final late = LocalStore(
      (name) async => held
          ? NativeDatabase.opened(database(), closeUnderlyingOnClose: false).interceptWith(_OpenElsewhere())
          : storage.open(name),
      'sari',
    );
    addTearDown(late.close);
    await expectLater(
      late.waiting(refused: true),
      throwsA(isA<OtherAppVersion>().having((error) => (error.stored, error.known), 'versions', (10, 11))),
    );
    held = false;
    expect((await late.waiting(refused: true)).single.clientId, 'one');
  });

  group('an entry this version cannot read', () {
    setUp(() async {
      await files.addRecord(
        NewExpense(
          clientId: 'later',
          garageId: _garage,
          vehicleId: 'a',
          occurredAt: DateTime.utc(2026, 12, 28),
          expense: const Expense(category: ExpenseCategory.parking),
          totalAmount: Decimal.fromInt(5000),
          currency: 'IDR',
        ),
        [_photo()],
      );
      database().execute("UPDATE local_records SET expense_json = '$_later'");
    });

    test('lets the others pass, unsent and untouched, and goes out once a version knows it', () async {
      await files.addReading(_reading('one'), [_photo()]);
      await engine.push();
      final rows = {for (final row in storage.rows()) row['client_id']: row};
      expect(rows['one']!['sync_status'], 'synced');
      expect((rows['later']!['sync_status'], rows['later']!['attempts']), ('failed', 0));
      expect(rows['later']!['expense_json'], _later);
      expect((server.records.length, server.attachments.length), (1, 1));
      await engine.push(refusedToo: true);
      expect(storage.rows().firstWhere((row) => row['client_id'] == 'later'), rows['later']);

      // The next version knows the category. Nobody has to ask for it.
      database().execute(
        "UPDATE local_records SET expense_json = '{\"category\":\"parking\"}' WHERE client_id = 'later'",
      );
      await store.close();
      open();
      await engine.push();
      expect((server.records.length, server.attachments.length), (2, 2));
      expect(await store.waiting(refused: true), isEmpty);
    });

    test('an unreadable amount stays available for export without blocking the next record', () async {
      database().execute(
        "UPDATE local_records SET expense_json = '{\"category\":\"parking\"}', total_amount = 'unknown'",
      );
      await files.addReading(_reading('one'), []);
      await engine.push();
      final record = (await waiting()).single;
      expect(record.readable, isFalse);
      expect(record.attempts, 0);
      expect(server.records.length, 1);
      final body = jsonDecode(utf8.decode(await files.exportWork(await store.pendingWork()))) as Map<String, Object?>;
      expect((body['records']! as List).single, containsPair('totalAmount', 'unknown'));
    });

    test('is in the export with its file, word for word', () async {
      final work = await store.pendingWork();
      final body = jsonDecode(utf8.decode(await files.exportWork(work))) as Map<String, Object?>;
      expect((body['records']! as List).single, containsPair('expenseJson', _later));
      final file = (body['files']! as List).single as Map<String, Object?>;
      expect(file['recordClientId'], 'later');
      expect(base64Decode(file['base64']! as String), _photo().bytes);
    });

    for (final offline in [false, true]) {
      testWidgets('waits in Needs attention for export or discard${offline ? ', offline too' : ''}', (tester) async {
        await tester.runAsync(store.close);
        // The same storage under the account that signs in here.
        storage.databases[_account] = storage.databases.remove('odometrix-sari')!;
        storage.files[_account.replaceFirst('odometrix-', '')] = storage.files.remove('sari')!;
        final shown = FakeServer(signedIn: true, vehicles: [vehicle('a', 'Avanza')]);
        final database = storage.databases[_account]!;
        final now = DateTime(2026, 12, 30, 9);
        await launch(tester, shown, storage: storage, at: '/attention', now: now);
        if (offline) {
          // Opened again from this device's copies, before any pass could look at the entry.
          database.execute("UPDATE local_records SET sync_status = 'pending', last_error = NULL");
          shown.reachable = false;
          final kept = {...page.savedPreferences};
          await tester.pumpWidget(const SizedBox());
          await launch(tester, shown, storage: storage, at: '/attention', now: now, saved: kept);
          expect(storage.rows().single['sync_status'], 'pending');
        }

        expect(find.text('Entry from another version'), findsOneWidget);
        expect(find.text('Not accepted (1)'), findsOneWidget);
        expect(find.textContaining('nota.jpg'), findsOneWidget);
        expect(find.widgetWithText(ActionButton, 'Correct'), findsNothing);
        page.savedCopies.clear();
        await tapVisible(tester, find.widgetWithText(ActionButton, 'Export'));
        expect(utf8.decode(page.savedCopies['odometrix-pending.json']!), contains('teleport'));
        expect(find.text('Not accepted (1)'), findsOneWidget);

        await tapVisible(tester, find.widgetWithText(ActionButton, 'Discard'));
        await tapVisible(tester, find.widgetWithText(ActionButton, 'Discard permanently'));
        expect(find.text('Nothing needs attention'), findsOneWidget);
        expect(shown.records, isEmpty);
        expect(storage.allFiles, isEmpty);
      });
    }
  });

  testWidgets('a newer version that was here says what to do, and nothing is lost', (tester) async {
    await tester.runAsync(() async {
      await files.addReading(_reading('one'), [_photo()]);
      await store.close();
    });
    database().execute('PRAGMA user_version = 12');
    storage.databases[_account] = storage.databases.remove('odometrix-sari')!;
    final shown = FakeServer(signedIn: true, vehicles: [vehicle('a', 'Avanza')]);
    await launch(tester, shown, storage: storage, at: '/history', now: DateTime(2026, 12, 30, 9));
    expect(find.textContaining('Close its other windows'), findsWidgets);
    expect(find.bySemanticsLabel('Sync: another version is open'), findsOneWidget);
    expect((storage.rows().single['sync_status'], storage.databases[_account]!.userVersion), ('pending', 12));
    expect(storage.allFiles, hasLength(1));
  });
}

/// The database is open already, with the tables of the older app.
class _OpenElsewhere extends QueryInterceptor {
  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) => executor.ensureOpen(_OlderApp());
}

class _OlderApp extends QueryExecutorUser {
  @override
  int get schemaVersion => 10;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}
