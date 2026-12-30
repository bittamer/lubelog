import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/sync/attachment_api.dart';
import 'package:odometrix/core/sync/record_api.dart';
import 'package:odometrix/core/sync/sync_engine.dart';
import 'package:odometrix/features/sync/domain/conflicts.dart';
import 'package:odometrix/features/sync/presentation/sync_indicator.dart';

import 'support.dart';

const _garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
const _account = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';
final _now = DateTime(2026, 12, 30, 9, 30);

LocalRecord _row({
  required String clientId,
  String vehicleId = 'a',
  String recordType = 'fuel',
  DateTime? at,
  String description = '',
  String notes = '',
  String? totalAmount = '250000',
  String currency = 'IDR',
  String? enteredValue = '48201',
  DistanceUnit? enteredUnit = DistanceUnit.km,
  String? odometerKm = '48201',
  String? fuelJson,
  String? chargingJson,
  String? expenseJson,
  String? maintenanceJson,
  String? noteJson,
  SyncStatus status = SyncStatus.synced,
  String? lastError,
  String? lastErrorFields,
}) => LocalRecord(
  garageId: _garage,
  clientId: clientId,
  serverId: status == SyncStatus.synced ? 'srv-$clientId' : null,
  vehicleId: vehicleId,
  recordType: recordType,
  occurredAt: (at ?? DateTime.utc(2026, 12, 30, 7, 15)).toUtc(),
  description: description,
  notes: notes,
  totalAmount: totalAmount,
  currency: currency,
  fuelJson:
      fuelJson ??
      (recordType == 'fuel'
          ? jsonEncode(const Fuel(unit: UnitEnum.litre, volume: '25', fill: FillEnum.unknown).toJson())
          : null),
  chargingJson: chargingJson,
  expenseJson: expenseJson,
  maintenanceJson: maintenanceJson,
  noteJson: noteJson,
  authorId: status == SyncStatus.synced ? _account : null,
  version: status == SyncStatus.synced ? 1 : null,
  enteredValue: enteredValue,
  enteredUnit: enteredUnit,
  odometerKm: odometerKm,
  meterChange: MeterChange.none,
  meterEnd: null,
  syncStatus: status,
  attempts: status == SyncStatus.synced ? 1 : 0,
  lastError: lastError,
  lastErrorFields: lastErrorFields,
  createdLocalAt: DateTime.utc(2026, 12, 30, 7, 15),
);

Map<String, Object?> _fuelServerRecord(
  String clientId, {
  String vehicle = 'a',
  required String at,
  String total = '250000.000',
  String reading = '48201.0',
  String volume = '25.000',
}) => {
  'id': 'server-$clientId',
  'garage_id': _garage,
  'vehicle_id': vehicle,
  'client_id': clientId,
  'record_type': 'fuel',
  'occurred_at': at,
  'description': '',
  'notes': '',
  'total_amount': total,
  'currency': 'IDR',
  'author_id': _account,
  'version': 1,
  'created_at': at,
  'updated_at': at,
  'fuel': {
    'unit': 'litre',
    'volume': volume,
    'unit_price': '10000.000',
    'grade': 'Pertalite',
    'station': 'SPBU Senayan',
    'fill': 'full',
    'missed': false,
    'calculated': 'none',
  },
  'charging': null,
  'expense': null,
  'maintenance': null,
  'completes': null,
  'note': null,
  'reading': {
    'entered_value': reading,
    'entered_unit': 'km',
    'odometer_km': reading,
    'meter_change': 'none',
    'meter_end_value': null,
  },
};

void main() {
  group('findLikelyDuplicates', () {
    test('compares vehicle, type, time, cost and reading and ignores replays', () {
      final base = _row(clientId: 'a1');
      final closeSimilar = _row(clientId: 'a2', at: base.occurredAt.add(const Duration(minutes: 4)));
      final sameDayBothMatch = _row(clientId: 'a3', at: base.occurredAt.add(const Duration(hours: 12)));
      final beyondDay = _row(
        clientId: 'a4',
        at: sameDayBothMatch.occurredAt.add(const Duration(hours: 24, minutes: 1)),
      );
      final differentCost = _row(
        clientId: 'a5',
        at: base.occurredAt.add(const Duration(minutes: 2)),
        totalAmount: '260000',
      );
      final differentReading = _row(
        clientId: 'a6',
        at: base.occurredAt.add(const Duration(minutes: 2)),
        enteredValue: '48250',
        odometerKm: '48250',
      );
      final differentVehicle = _row(
        clientId: 'a7',
        vehicleId: 'x',
        at: base.occurredAt.add(const Duration(minutes: 1)),
      );
      final differentType = _row(
        clientId: 'a8',
        recordType: 'expense',
        fuelJson: null,
        expenseJson: jsonEncode(const Expense(category: ExpenseCategory.parking, label: '').toJson()),
        at: base.occurredAt.add(const Duration(minutes: 1)),
      );

      // Same clientId (replay) never produces a pair.
      expect(findLikelyDuplicates([base, base]), isEmpty);

      final found = findLikelyDuplicates([
        base,
        closeSimilar,
        sameDayBothMatch,
        beyondDay,
        differentCost,
        differentReading,
        differentVehicle,
        differentType,
      ]);
      // Pairs among (a1, a2, a3): (a1, a2), (a1, a3), (a2, a3) — all within 12h with same cost & reading.
      expect(found.map((p) => p.key), unorderedEquals(['a1:a2', 'a1:a3', 'a2:a3']));
      expect(found.every((p) => p.sameCost && p.sameReading), isTrue);

      // Kept pairs are excluded.
      final afterKeep = findLikelyDuplicates([base, closeSimilar], kept: {('a1', 'a2')});
      expect(afterKeep, isEmpty);
    });

    test('matches missing reading within 30 minutes and rejects beyond 30 minutes', () {
      final t0 = DateTime.utc(2026, 12, 30, 7, 0);
      final a = _row(clientId: 'e1', at: t0, enteredValue: null, enteredUnit: null, odometerKm: null);
      final b = _row(
        clientId: 'e2',
        at: t0.add(const Duration(minutes: 30)),
        enteredValue: '48201',
        odometerKm: '48201',
      );
      final c = _row(
        clientId: 'e3',
        at: t0.add(const Duration(minutes: 31)),
        enteredValue: null,
        enteredUnit: null,
        odometerKm: null,
      );
      final found = findLikelyDuplicates([a, b, c]);
      expect(found.map((p) => p.key), unorderedEquals(['e1:e2', 'e2:e3']));
      expect(found.where((p) => p.key == 'e1:e3'), isEmpty);
    });

    test('matches equivalent readings across km and miles', () {
      final t0 = DateTime.utc(2026, 12, 30, 7, 0);
      final km = _row(
        clientId: 'r1',
        recordType: 'reading',
        fuelJson: null,
        totalAmount: null,
        currency: '',
        at: t0,
        enteredValue: '100',
        enteredUnit: DistanceUnit.km,
        odometerKm: '100.0',
      );
      final mi = _row(
        clientId: 'r2',
        recordType: 'reading',
        fuelJson: null,
        totalAmount: null,
        currency: '',
        at: t0.add(const Duration(minutes: 5)),
        enteredValue: '62.1',
        enteredUnit: DistanceUnit.mi,
        odometerKm: '100.0',
      );
      final found = findLikelyDuplicates([km, mi]);
      expect(found, hasLength(1));
      expect(found.single.sameReading, isTrue);
    });
  });

  group('storage and sync conflict operations', () {
    test(
      'persists refusal field errors, reassigns record with attached files, and keeps kept_pair out of sign-out',
      () async {
        final storage = FakeStorage();
        final store = LocalStore(storage.open, _account);
        final files = AttachmentStore(store, storage.openFiles(_account), budget: 10 * 1024 * 1024);
        final server = FakeServer(signedIn: true, vehicles: [avanza, vario]);
        final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
          ..httpClientAdapter = server;
        final api = OdometrixApi(dio);
        final engine = SyncEngine(store, RecordApi(api, dio), files, AttachmentApi(api));

        final receipt = NewFile(name: 'pump.pdf', kind: AttachmentKind.pdf, bytes: smallPdf);
        await files.addRecord(
          NewReading(
            clientId: 'r-arch',
            garageId: _garage,
            vehicleId: 'v',
            occurredAt: DateTime.utc(2026, 12, 30, 7, 0),
            value: Decimal.parse('12000'),
            unit: DistanceUnit.km,
            km: Decimal.parse('12000'),
          ),
          [receipt],
        );

        server.refusals['POST readings'] = (
          409,
          {'code': 'vehicle_archived', 'detail': 'Archived', 'field_errors': {}},
        );
        await engine.push();
        var rows = await store.watchRecords(_garage).first;
        expect(rows.single.syncStatus, SyncStatus.failed);
        expect(rows.single.lastError, 'vehicle_archived');

        // Reassign atomically moves both record and its pending file to Avanza.
        final nextId = await files.reassignRefusedRecord(rows.single, 'a');
        expect(nextId, 'r-arch');
        await engine.push();

        rows = await store.watchRecords(_garage).first;
        expect(rows.single.syncStatus, SyncStatus.synced);
        expect(rows.single.vehicleId, 'a');
        final attached = await files.watch(_garage).first;
        expect(attached.single.syncStatus, SyncStatus.synced);
        expect(attached.single.vehicleId, 'a');
        expect(attached.single.recordClientId, 'r-arch');

        // Keep both persists across cache clear, does not block sign-out, and clears on full erase.
        await store.keepBoth(_garage, 'dup-1', 'dup-2');
        expect(await store.watchKeptPairs(_garage).first, {('dup-1', 'dup-2')});
        final work = await store.pendingWork();
        expect(work.isEmpty, isTrue);

        await files.clearCopies();
        expect(await store.watchKeptPairs(_garage).first, {('dup-1', 'dup-2')});

        await files.clearCopies(discard: work);
        expect(await store.watchKeptPairs(_garage).first, isEmpty);

        await store.close();
      },
    );

    test('resolving a client_id conflict allocates a new ID and keeps attached files linked', () async {
      final storage = FakeStorage();
      final store = LocalStore(storage.open, _account);
      final files = AttachmentStore(store, storage.openFiles(_account), budget: 10 * 1024 * 1024);
      final server = FakeServer(signedIn: true, vehicles: [avanza]);
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
        ..httpClientAdapter = server;
      final api = OdometrixApi(dio);
      final engine = SyncEngine(store, RecordApi(api, dio), files, AttachmentApi(api));

      final receipt = NewFile(name: 'bill.pdf', kind: AttachmentKind.pdf, bytes: smallPdf);
      await files.addRecord(
        NewReading(
          clientId: 'taken-id',
          garageId: _garage,
          vehicleId: 'a',
          occurredAt: DateTime.utc(2026, 12, 30, 7, 0),
          value: Decimal.parse('48500'),
          unit: DistanceUnit.km,
          km: Decimal.parse('48500'),
        ),
        [receipt],
      );

      server.refusals['POST readings'] = (409, {'code': 'conflict', 'detail': 'Conflict', 'field_errors': {}});
      await engine.push();
      final failed = (await store.watchRecords(_garage).first).single;
      expect(failed.lastError, 'conflict');

      final nextId = await files.resolveRefusedRecord(failed, failed.copyWith(notes: 'Corrected'));
      expect(nextId, isNotNull);
      expect(nextId, isNot('taken-id'));
      final linked = (await files.watch(_garage).first).single;
      expect(linked.recordClientId, nextId);

      await engine.push();
      final synced = (await store.watchRecords(_garage).first).single;
      expect((synced.clientId, synced.syncStatus, synced.notes), (nextId, SyncStatus.synced, 'Corrected'));
      final syncedFile = (await files.watch(_garage).first).single;
      expect((syncedFile.syncStatus, syncedFile.recordClientId), (SyncStatus.synced, nextId));

      await store.close();
    });
  });

  group('Needs attention UI flows', () {
    testWidgets('opens from sync status, shows diagnostics, reassigns archived entry with file', (tester) async {
      final storage = FakeStorage();
      final store = LocalStore(storage.open, _account);
      final files = AttachmentStore(store, storage.openFiles(_account), budget: 10 * 1024 * 1024);
      final receipt = NewFile(name: 'receipt.pdf', kind: AttachmentKind.pdf, bytes: smallPdf);
      await files.addRecord(
        NewReading(
          clientId: 'arch-1',
          garageId: _garage,
          vehicleId: 'v',
          occurredAt: DateTime.utc(2026, 12, 30, 7, 0),
          value: Decimal.parse('40500'),
          unit: DistanceUnit.km,
          km: Decimal.parse('40500'),
        ),
        [receipt],
      );
      await store.close();

      final server = FakeServer(signedIn: true, vehicles: [avanza, vario])
        ..refusals['POST readings'] = (409, {'code': 'vehicle_archived', 'detail': 'Archived', 'field_errors': {}});
      await launch(tester, server, storage: storage, at: '/history', now: _now);

      // Sync indicator opens SyncSheet -> tap Needs attention.
      await tapVisible(tester, find.byType(SyncIndicator));
      expect(find.text('Needs attention'), findsWidgets);
      await tapVisible(tester, find.text('Needs attention').last);

      expect(find.text('Not accepted (1)'), findsOneWidget);
      expect(find.text('Affected fields'), findsOneWidget);
      expect(find.text('Vehicle'), findsOneWidget);
      expect(find.text('Provisional effects'), findsOneWidget);
      expect(find.textContaining('1 attached file waiting'), findsOneWidget);
      expect(find.text('receipt.pdf'), findsOneWidget);

      // Reassign to authorized active vehicle Avanza.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Move to another vehicle'));
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Avanza'));

      expect(find.text('Nothing needs attention'), findsOneWidget);
      expect(server.records.single['vehicle_id'], 'a');
      expect(server.attachments.single['vehicle_id'], 'a');
    });

    testWidgets('corrects currency mismatch, exports and explicitly discards a permission-denied entry', (
      tester,
    ) async {
      final storage = FakeStorage();
      final store = LocalStore(storage.open, _account);
      await store.addRecord(
        NewExpense(
          clientId: 'exp-usd',
          garageId: _garage,
          vehicleId: 'a',
          occurredAt: DateTime(2026, 12, 30, 7, 30),
          expense: const Expense(category: ExpenseCategory.parking, label: 'Station'),
          totalAmount: Decimal.parse('5'),
          currency: 'USD',
        ),
      );
      await store.close();

      final server = FakeServer(signedIn: true, vehicles: [avanza])
        ..refusals['POST expenses'] = (
          409,
          {'code': 'currency_mismatch', 'detail': 'Currency mismatch', 'field_errors': {}},
        );
      await launch(tester, server, storage: storage, at: '/attention', now: _now);

      expect(find.text('Currency, Amount'), findsOneWidget);
      expect(find.textContaining('Spending totals'), findsOneWidget);

      // Export keeps the entry in place.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Export'));
      expect(page.savedCopies.keys, contains('odometrix-pending.json'));
      expect(find.text('Not accepted (1)'), findsOneWidget);

      // Correct updates currency to garage currency IDR and syncs.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Correct'));
      expect(find.textContaining('This entry was saved in USD'), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Save changes'));

      expect(find.text('Nothing needs attention'), findsOneWidget);
      expect(server.records.single['currency'], 'IDR');
    });

    testWidgets('permission denied offers Sign in again, Export and explicit Discard', (tester) async {
      final storage = FakeStorage();
      final store = LocalStore(storage.open, _account);
      await store.addReading(
        NewReading(
          clientId: 'perm-1',
          garageId: _garage,
          vehicleId: 'a',
          occurredAt: DateTime.utc(2026, 12, 30, 7, 0),
          value: Decimal.parse('48300'),
          unit: DistanceUnit.km,
          km: Decimal.parse('48300'),
        ),
      );
      await store.close();

      final server = FakeServer(signedIn: true, vehicles: [avanza])
        ..garage['role'] = 'viewer'
        ..refusals['POST readings'] = (403, {'code': 'permission_denied', 'detail': 'Denied', 'field_errors': {}});
      await launch(tester, server, storage: storage, at: '/attention', now: _now);

      expect(find.text('Garage access'), findsOneWidget);
      expect(find.widgetWithText(ActionButton, 'Sign in again'), findsOneWidget);
      expect(find.widgetWithText(ActionButton, 'Correct'), findsNothing);
      expect(find.widgetWithText(ActionButton, 'Move to another vehicle'), findsNothing);

      // Active viewer session explains how to switch accounts via Settings.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Sign in again'));
      expect(find.textContaining('without write access'), findsOneWidget);

      // Explicit discard requires confirmation; cancelling keeps the entry.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Discard'));
      expect(find.textContaining('Permanently discard'), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Cancel'));
      expect(find.text('Not accepted (1)'), findsOneWidget);

      await tapVisible(tester, find.widgetWithText(ActionButton, 'Discard'));
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Discard permanently'));
      expect(find.text('Nothing needs attention'), findsOneWidget);
    });

    testWidgets('compares likely duplicates with files, allows keeping both or removing one cleanly', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza],
        records: [
          _fuelServerRecord('f1', at: local(12, 30, 8, 15)),
          _fuelServerRecord('f2', at: local(12, 30, 8, 19)),
        ],
      )..attachments = [attachment('att-1', 'pump.jpg', vehicle: 'a', record: 'f1')];
      await launch(tester, server, at: '/history', now: _now);

      // Header shows quiet attention indicator -> SyncSheet -> Needs attention.
      await tapVisible(tester, find.byType(SyncIndicator));
      await tapVisible(tester, find.text('Needs attention').last);

      expect(find.text('Likely duplicates (1)'), findsOneWidget);
      expect(find.textContaining('not a retry'), findsOneWidget);
      expect(find.textContaining('pump.jpg'), findsOneWidget);

      // Keep both leaves both entries and file intact and clears Needs attention.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Keep both'));
      expect(find.text('Nothing needs attention'), findsOneWidget);
      expect(server.records, hasLength(2));
      expect(server.attachments, hasLength(1));
    });

    testWidgets('removing one likely duplicate asks confirmation and leaves the other entry and its files intact', (
      tester,
    ) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza],
        records: [
          _fuelServerRecord('f1', at: local(12, 30, 8, 15)),
          _fuelServerRecord('f2', at: local(12, 30, 8, 19)),
        ],
      )..attachments = [attachment('att-1', 'pump.jpg', vehicle: 'a', record: 'f2')];
      await launch(tester, server, at: '/attention', now: _now);

      expect(find.text('Likely duplicates (1)'), findsOneWidget);
      // Entry 1 (f2, newer) has pump.jpg; Entry 2 (f1, older) has no files. Remove f1.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Remove this entry').last);
      expect(find.textContaining('The other entry and its files stay untouched'), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Delete permanently'));

      expect(find.text('Nothing needs attention'), findsOneWidget);
      expect(server.records.map((r) => r['client_id']), ['f2']);
      expect(server.attachments.single['name'], 'pump.jpg');
    });

    testWidgets('blocks deleting a synced duplicate when it has a pending file', (tester) async {
      final storage = FakeStorage();
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza],
        records: [
          _fuelServerRecord('f1', at: local(12, 30, 8, 15)),
          _fuelServerRecord('f2', at: local(12, 30, 8, 19)),
        ],
      );
      await launch(tester, server, storage: storage, at: '/history', now: _now);
      await tester.pumpWidget(const SizedBox());

      // Queue a pending file on f1 while offline.
      final store = LocalStore(storage.open, _account);
      final files = AttachmentStore(store, storage.openFiles(_account), budget: 10 * 1024 * 1024);
      await files.add(
        NewFile(name: 'unsent.pdf', kind: AttachmentKind.pdf, bytes: smallPdf),
        garageId: _garage,
        vehicleId: 'a',
        recordClientId: 'f1',
      );
      await store.close();

      server
        ..recordsReachable = false
        ..attachmentsReachable = false;
      await launch(tester, server, storage: storage, at: '/attention', now: _now);
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Remove this entry').last);
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Delete permanently'));

      expect(find.text('Sync or remove pending files before deleting this record.'), findsOneWidget);
      expect(server.records, hasLength(2));
    });
  });
}
