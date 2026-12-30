import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/router.dart';
import 'package:odometrix/app/sheet.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/history/domain/history_filter.dart';
import 'package:odometrix/features/history/presentation/history_screen.dart';
import 'package:odometrix/features/history/presentation/record_row.dart';
import 'package:odometrix/features/vehicles/domain/vehicle_choice.dart';

import 'support.dart';

final _now = DateTime(2026, 12, 29, 14, 5);
final _vario160 = vehicle('v160', 'Vario 160', type: 'motorcycle');

const _garageId = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
const _accountId = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';

LocalRecord _localRecord({
  required String clientId,
  String vehicleId = 'a',
  required RecordType type,
  required DateTime occurredAt,
  String description = '',
  String notes = '',
  String? totalAmount,
  String currency = 'IDR',
  Fuel? fuel,
  Charging? charging,
  Maintenance? maintenance,
  Expense? expense,
  Note? note,
  String? odometerKm,
  SyncStatus syncStatus = SyncStatus.synced,
}) => LocalRecord(
  garageId: _garageId,
  clientId: clientId,
  serverId: syncStatus == SyncStatus.synced ? 'server-$clientId' : null,
  vehicleId: vehicleId,
  recordType: type.value,
  occurredAt: occurredAt.toUtc(),
  description: description,
  notes: notes,
  totalAmount: totalAmount,
  currency: currency,
  fuelJson: fuel == null ? null : jsonEncode(fuel.toJson()),
  chargingJson: charging == null ? null : jsonEncode(charging.toJson()),
  maintenanceJson: maintenance == null ? null : jsonEncode(maintenance.toJson()),
  expenseJson: expense == null ? null : jsonEncode(expense.toJson()),
  noteJson: note == null ? null : jsonEncode(note.toJson()),
  enteredValue: odometerKm,
  enteredUnit: odometerKm == null ? null : DistanceUnit.km,
  odometerKm: odometerKm,
  meterChange: MeterChange.none,
  syncStatus: syncStatus,
  attempts: 0,
  createdLocalAt: occurredAt.toUtc(),
);

/// Deterministic multi-year synthetic records across Avanza, XSR 155, Vario 160, Ioniq 5, and archived Vario 125.
List<Map<String, Object?>> _multiYearRecords() => [
  {
    ...readingRecord('f-dec-avanza', vehicle: 'a', at: local(12, 28, 9, 30), value: '48612.0'),
    'record_type': 'fuel',
    'total_amount': '250000.000',
    'currency': 'IDR',
    'notes': 'Full tank before holiday',
    'fuel': {
      'unit': 'litre',
      'volume': '19.230',
      'unit_price': '13000.000',
      'grade': 'Pertamax',
      'station': 'SPBU Senayan',
      'fill': 'full',
      'missed': false,
      'calculated': 'none',
    },
  },
  {
    ...readingRecord('m-dec-xsr', vehicle: 'x', at: local(12, 18, 10, 15), value: '18742.0'),
    'record_type': 'maintenance',
    'description': 'Oil change and chain check',
    'notes': 'Used synthetic 10W-40',
    'total_amount': '325000.000',
    'currency': 'IDR',
    'maintenance': {
      'category': 'service',
      'workshop': 'Bengkel Utama Bandung',
      'tags': ['routine', 'warranty'],
      'items': [
        {'description': 'Engine oil filter', 'amount': '85000.000'},
        {'description': 'Chain tensioning', 'amount': '40000.000'},
      ],
    },
  },
  {
    ...readingRecord('e-dec-vario160', vehicle: 'v160', at: local(12, 12, 16, 40)),
    'record_type': 'expense',
    'reading': null,
    'total_amount': '170000.000',
    'currency': 'IDR',
    'notes': 'Annual sticker',
    'expense': {'category': 'registration_tax', 'label': 'STNK renewal'},
  },
  {
    ...readingRecord('c-nov-ioniq', vehicle: 'i', at: local(11, 22, 20, 10), value: '9410.0'),
    'record_type': 'charging',
    'total_amount': '45000.000',
    'currency': 'IDR',
    'charging': {'location': 'home', 'energy_kwh': '25.000', 'power_kw': '7.400', 'current': 'ac'},
  },
  {
    ...readingRecord(
      'n-nov-xsr',
      vehicle: 'x',
      at: local(11, 10, 11, 0),
      value: '18410.0',
      notes: 'Front brake squeak',
    ),
    'record_type': 'note',
    'note': {
      'tags': ['brakes', 'rain'],
      'related_id': null,
    },
  },
  // October 2026: non-monetary month (reading only) -> must never show Rp 0.
  readingRecord('r-oct-avanza', vehicle: 'a', at: local(10, 15, 8, 0), value: '47900.0', notes: 'Monthly check'),
  // July 2026: repair visit + fuel in different grade.
  {
    ...readingRecord('m-jul-avanza', vehicle: 'a', at: local(7, 5, 14, 0), value: '45200.0'),
    'record_type': 'maintenance',
    'description': 'Brake pad replacement',
    'total_amount': '650000.000',
    'currency': 'IDR',
    'maintenance': {
      'category': 'repair',
      'workshop': 'AutoCare Selatan',
      'tags': ['brakes'],
      'items': [
        {'description': 'Front ceramic pads', 'amount': '500000.000'},
      ],
    },
  },
  {
    ...readingRecord('f-jul-vario160', vehicle: 'v160', at: local(7, 2, 7, 45), value: '6200.0'),
    'record_type': 'fuel',
    'total_amount': '50000.000',
    'currency': 'IDR',
    'fuel': {
      'unit': 'litre',
      'volume': '5.000',
      'unit_price': '10000.000',
      'grade': 'Pertalite',
      'station': 'SPBU Sudirman',
      'fill': 'partial',
      'missed': false,
      'calculated': 'none',
    },
  },
  // 2025 & 2024 multi-year history.
  {
    ...readingRecord('e-2025-avanza', vehicle: 'a', at: DateTime(2025, 11, 20, 12, 0).toUtc().toIso8601String()),
    'record_type': 'expense',
    'reading': null,
    'total_amount': '125000.000',
    'currency': 'IDR',
    'expense': {'category': 'tolls', 'label': 'Trans-Java Toll'},
  },
  {
    ...readingRecord('m-2024-xsr', vehicle: 'x', at: DateTime(2024, 6, 14, 9, 0).toUtc().toIso8601String()),
    'record_type': 'maintenance',
    'reading': null,
    'description': 'Install tail tidy',
    'total_amount': '0.000',
    'currency': 'IDR',
    'maintenance': {
      'category': 'upgrade',
      'workshop': 'Home garage',
      'tags': ['diy'],
    },
  },
  // Archived vehicle record (stays on server until loaded on demand).
  readingRecord('arch-dec-vario', vehicle: 'v', at: local(12, 5, 8, 0), value: '40120.0'),
];

Finder _inHistory(Finder finder) => find.descendant(of: find.byType(HistoryScreen), matching: finder);

void main() {
  group('HistoryFilter & monthly grouping unit tests', () {
    final records = [
      _localRecord(
        clientId: 'm1',
        vehicleId: 'a',
        type: RecordType.maintenance,
        occurredAt: DateTime(2026, 12, 20, 10),
        description: 'Major service',
        notes: 'Checked coolant',
        totalAmount: '500000',
        maintenance: const Maintenance(
          category: VisitCategory.service,
          workshop: 'Bengkel Nusantara',
          tags: ['warranty', 'routine'],
          items: [
            WorkItem(
              description: 'Spark plug set',
              amount: '150000',
              additionalProperties: {'notes': 'Iridium plugs installed'},
            ),
          ],
        ),
      ),
      _localRecord(
        clientId: 'f1',
        vehicleId: 'a',
        type: RecordType.fuel,
        occurredAt: DateTime(2026, 12, 10, 9),
        totalAmount: '250000.5',
        fuel: const Fuel(unit: UnitEnum.litre, volume: '19.2', grade: 'Pertamax', station: 'SPBU Senayan'),
      ),
      // Refused entry in a different currency: must not be added to IDR total.
      _localRecord(
        clientId: 'e-usd',
        vehicleId: 'a',
        type: RecordType.expense,
        occurredAt: DateTime(2026, 12, 5, 8),
        totalAmount: '15.00',
        currency: 'USD',
        expense: const Expense(category: ExpenseCategory.parking, label: 'Airport deck'),
        syncStatus: SyncStatus.failed,
      ),
      // November: non-monetary only (reading + note).
      _localRecord(
        clientId: 'r1',
        vehicleId: 'x',
        type: RecordType.reading,
        occurredAt: DateTime(2026, 11, 25, 17),
        odometerKm: '18204.0',
      ),
      _localRecord(
        clientId: 'n1',
        vehicleId: 'x',
        type: RecordType.note,
        occurredAt: DateTime(2026, 11, 12, 11),
        notes: 'Chain squeak after rain',
        note: const Note(tags: ['chain', 'rain']),
      ),
      // October: explicit free maintenance (0.000) -> recorded total IS Decimal.zero.
      _localRecord(
        clientId: 'm-free',
        vehicleId: 'x',
        type: RecordType.maintenance,
        occurredAt: DateTime(2026, 10, 4, 10),
        description: 'Warranty recall check',
        totalAmount: '0',
        maintenance: const Maintenance(category: VisitCategory.repair, workshop: 'Dealer'),
      ),
      // 2025: charging session.
      _localRecord(
        clientId: 'c1',
        vehicleId: 'i',
        type: RecordType.charging,
        occurredAt: DateTime(2025, 8, 15, 19),
        totalAmount: '60000',
        charging: const Charging(location: LocationEnum.public, energyKwh: '20'),
      ),
    ];

    test('groups by month with recorded totals counted once and omits zero on non-monetary months', () {
      final months = groupHistoryByMonth(
        records: records,
        gaps: const [(vehicleId: 'v', month: '2026-12', records: 2)],
        filter: const HistoryFilter(),
        now: _now,
        garageCurrency: 'IDR',
      );
      expect(months.map((m) => m.key), ['2026-12', '2026-11', '2026-10', '2025-08']);
      // Dec: 500000 + 250000.5 = 750000.5 (work item 150000 is NOT added; USD 15 is excluded).
      expect(months[0].recordedTotal, Decimal.parse('750000.5'));
      expect(months[0].monetaryRecordCount, 2);
      expect(months[0].otherCurrencyCount, 1);
      expect(months[0].isPartial, isTrue);
      // Nov: readings + notes only -> recordedTotal must be null, never zero.
      expect(months[1].recordedTotal, isNull);
      expect(months[1].monetaryRecordCount, 0);
      // Oct: explicit free maintenance -> recordedTotal is Decimal.zero.
      expect(months[2].recordedTotal, Decimal.zero);
      expect(months[2].monetaryRecordCount, 1);
      // Aug 2025: charging 60000.
      expect(months[3].recordedTotal, Decimal.parse('60000'));
    });

    test('searches description, notes, workshop, station, grade, expense label, tags and work item titles/notes', () {
      List<String> matchIds(String query) => [
        for (final r in records)
          if (HistoryFilter(query: query).matches(r, now: _now)) r.clientId,
      ];
      expect(matchIds('major'), ['m1']);
      expect(matchIds('coolant'), ['m1']);
      expect(matchIds('nusantara'), ['m1']);
      expect(matchIds('spark plug'), ['m1']);
      expect(matchIds('iridium'), ['m1']);
      expect(matchIds('warranty'), ['m1', 'm-free']);
      expect(matchIds('routine'), ['m1']);
      expect(matchIds('senayan'), ['f1']);
      expect(matchIds('pertamax'), ['f1']);
      expect(matchIds('airport deck'), ['e-usd']);
      expect(matchIds('rain'), ['n1']);
      expect(matchIds('nusantara iridium'), ['m1']);
      expect(matchIds('nonexistent-term'), isEmpty);
    });

    test('filters by record types, maintenance categories, expense categories, tags and fuel grade', () {
      List<String> ids(HistoryFilter filter) => [
        for (final r in records)
          if (filter.matches(r, now: _now)) r.clientId,
      ];
      expect(ids(const HistoryFilter(types: {RecordType.fuel})), ['f1']);
      expect(ids(const HistoryFilter(types: {RecordType.reading, RecordType.note})), ['r1', 'n1']);
      expect(ids(const HistoryFilter(maintenanceCategories: {VisitCategory.repair})), ['m-free']);
      expect(
        ids(
          const HistoryFilter(
            types: {RecordType.fuel, RecordType.maintenance},
            maintenanceCategories: {VisitCategory.service},
          ),
        ),
        ['m1', 'f1'],
      );
      expect(ids(const HistoryFilter(expenseCategories: {ExpenseCategory.parking})), ['e-usd']);
      expect(ids(const HistoryFilter(expenseCategories: {ExpenseCategory.tolls})), isEmpty);
      expect(ids(const HistoryFilter(tags: {'CHAIN'})), ['n1']);
      expect(ids(const HistoryFilter(tags: {'warranty', 'rain'})), ['m1', 'n1']);
      expect(ids(const HistoryFilter(fuelGrade: 'pertamax')), ['f1']);
      expect(ids(const HistoryFilter(fuelGrade: 'Pertalite')), isEmpty);
    });

    test('filters by date presets and custom inclusive calendar bounds', () {
      List<String> ids(HistoryFilter filter) => [
        for (final r in records)
          if (filter.matches(r, now: _now)) r.clientId,
      ];
      expect(ids(const HistoryFilter(datePreset: HistoryDatePreset.thisMonth)), ['m1', 'f1', 'e-usd']);
      expect(ids(const HistoryFilter(datePreset: HistoryDatePreset.lastMonth)), ['r1', 'n1']);
      expect(ids(const HistoryFilter(datePreset: HistoryDatePreset.last3Months)), [
        'm1',
        'f1',
        'e-usd',
        'r1',
        'n1',
        'm-free',
      ]);
      expect(ids(const HistoryFilter(datePreset: HistoryDatePreset.thisYear)), [
        'm1',
        'f1',
        'e-usd',
        'r1',
        'n1',
        'm-free',
      ]);
      expect(
        ids(
          HistoryFilter(
            datePreset: HistoryDatePreset.custom,
            startDate: DateTime(2026, 11, 12),
            endDate: DateTime(2026, 12, 10),
          ),
        ),
        ['f1', 'e-usd', 'r1', 'n1'],
      );
    });

    test('extractHistoryFacets deduplicates and sorts tags and fuel grades', () {
      final facets = extractHistoryFacets(records);
      expect(facets.tags, ['chain', 'rain', 'routine', 'warranty']);
      expect(facets.fuelGrades, ['Pertamax']);
    });

    test('historyFilterProvider supports programmatic drill-down apply and clear', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(historyFilterProvider.notifier);

      controller.apply(
        vehicleId: 'v',
        updateVehicle: true,
        query: 'brake',
        maintenanceCategories: {VisitCategory.repair},
        tags: {'brakes'},
        fuelGrade: 'Pertamax',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 12, 31),
      );
      final state = container.read(historyFilterProvider);
      expect(state.vehicleId, 'v');
      expect(state.query, 'brake');
      expect(state.types, {RecordType.maintenance});
      expect(state.maintenanceCategories, {VisitCategory.repair});
      expect(state.tags, {'brakes'});
      expect(state.fuelGrade, 'Pertamax');
      expect(state.datePreset, HistoryDatePreset.custom);
      expect(state.isActive, isTrue);

      controller.clear();
      expect(container.read(historyFilterProvider), const HistoryFilter());
    });
  });

  group('HistoryScreen widget & integration tests', () {
    testWidgets('offline search, filters, recorded totals, empty-filter state, pending/refused/editing & receipt', (
      tester,
    ) async {
      final storage = FakeStorage();
      final server =
          FakeServer(signedIn: true, vehicles: [avanza, xsr, _vario160, ioniq, vario], records: _multiYearRecords())
            ..attachments = [
              attachment('rec-img', 'workshop-receipt.jpg', vehicle: 'x', record: 'm-dec-xsr', size: 2048),
            ]
            ..contents['rec-img'] = receipt;

      // Visit online once and open the receipt so it is cached locally for offline viewing.
      await launch(
        tester,
        server,
        storage: storage,
        at: '/history/record/file?record=m-dec-xsr&file=rec-img',
        now: _now,
      );
      await showPhotos(tester);
      await tester.tap(find.byType(RoundButton).first);
      await settle(tester);

      // Add an offline pending record, a refused record, and a saved stale correction edit.
      await tester.runAsync(() async {
        final store = LocalStore(storage.open, _accountId);
        final files = AttachmentStore(store, storage.openFiles(_accountId), budget: 10 * 1024 * 1024);
        await files.addRecord(
          NewRecord(
            clientId: 'pending-note',
            garageId: _garageId,
            vehicleId: 'i',
            occurredAt: DateTime(2026, 12, 27, 15, 0),
            notes: 'Tire pressure topped up offline',
            note: const Note(tags: ['tires']),
          ),
          const [],
        );
        await files.addRecord(
          NewReading(
            clientId: 'refused-arch',
            garageId: _garageId,
            vehicleId: 'v',
            occurredAt: DateTime(2026, 12, 26, 12, 0),
            value: Decimal.parse('40200'),
            unit: DistanceUnit.km,
            km: Decimal.parse('40200'),
          ),
          const [],
        );
        final allLocal = await store.watchRecords(_garageId).first;
        final refusedRow = allLocal.firstWhere((r) => r.clientId == 'refused-arch');
        await store.endAttempt(refusedRow, 'vehicle_archived', refused: true);
        final existing = allLocal.firstWhere((r) => r.clientId == 'm-dec-xsr');
        await store.preserveCorrection(existing.copyWith(notes: 'Updated offline note'));
        await store.close();
      });

      // Reopen completely offline!
      final saved = {...page.savedPreferences};
      await tester.pumpWidget(const SizedBox());
      server.reachable = false;
      await launch(tester, server, storage: storage, at: '/history', now: _now, saved: saved);

      // Monthly recorded spending totals: Dec = 250k + 325k + 170k = 745,000 (work items counted once, Partial kept).
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('Rp\u00a0745,000'), findsOneWidget);
      expect(find.text('Partial'), findsOneWidget);
      // Pending, refused, and saved edit are all visible offline.
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Not accepted'), findsOneWidget);
      expect(find.textContaining('Review my edit'), findsOneWidget);

      // Filter to Odometer only (October 2026 reading + archived/refused readings): no monetary records -> never shows Rp 0.
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Filters')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Odometer')));
      expect(find.text('October 2026'), findsOneWidget);
      expect(find.text('Recorded spending'), findsNothing);
      expect(find.text('Rp\u00a00'), findsNothing);
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Clear filters')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Filters')));

      // Search across workshop / work item offline.
      await tester.enterText(find.byType(TextField), 'tensioning');
      await settle(tester);
      expect(find.byType(RecordRow), findsOneWidget);
      expect(find.text('Oil change and chain check'), findsOneWidget);
      // Filtered monthly total reflects only matching records (325,000) in both header and row.
      expect(find.text('Rp\u00a0325,000'), findsNWidgets(2));

      // Open the record detail and its cached receipt offline, then return.
      await tapVisible(tester, find.byType(RecordRow));
      expect(find.text('workshop-receipt.jpg'), findsOneWidget);
      await tapVisible(tester, find.text('workshop-receipt.jpg'));
      await showPhotos(tester);
      expect(find.byType(Image), findsOneWidget);
      // Close file viewer -> back to RecordSheet -> close RecordSheet -> back to filtered History.
      await tester.tap(find.byType(RoundButton).hitTestable().first);
      await settle(tester);
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byType(RoundButton)).first);
      await settle(tester);
      // Search filter is still preserved!
      expect(find.byType(RecordRow), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'tensioning');

      // Search something that matches nothing -> distinct empty-filter state (NOT "Nothing logged yet").
      await tester.enterText(find.byType(TextField), 'does-not-exist-xyz');
      await settle(tester);
      expect(find.text('No matching records'), findsOneWidget);
      expect(find.text('Nothing logged yet'), findsNothing);

      // Clear filters -> restores full timeline.
      await tapVisible(tester, find.widgetWithText(ActionButton, 'Clear filters'));
      expect(find.text('No matching records'), findsNothing);
      expect(find.text('December 2026'), findsOneWidget);

      // Expand Filters panel and filter by Expense -> Registration and tax offline.
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Filters')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Expense')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Registration and tax')));
      expect(find.byType(RecordRow), findsOneWidget);
      expect(find.text('Registration and tax · STNK renewal'), findsOneWidget);

      // Clear filters, then filter by Tag (#brakes) offline.
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Clear filters')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, '#brakes')));
      expect(find.byType(RecordRow), findsNWidgets(2)); // Nov note + Jul brake repair.

      // Clear filters, then filter by Fuel grade (Pertalite).
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Clear filters')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Pertalite')));
      expect(find.byType(RecordRow), findsOneWidget);
      expect(find.text('July 2026'), findsOneWidget);

      // Date preset filter: Last month (November 2026 only).
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Clear filters')));
      await tapVisible(tester, _inHistory(find.widgetWithText(TextButton, 'Last month')));
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('December 2026'), findsNothing);
      expect(find.byType(RecordRow), findsNWidgets(2));
    });

    testWidgets('preserves scroll position and filters when opening RecordSheet and receipt then returning', (
      tester,
    ) async {
      final browser = FakeBrowser(tester);
      // Create 20 records across several months so the list scrolls well past 1 viewport.
      final many = [
        for (var i = 0; i < 20; i++)
          {
            ...readingRecord(
              'r-$i',
              vehicle: i.isEven ? 'a' : 'x',
              at: DateTime(2026, 12 - (i ~/ 4), 28 - (i % 4) * 5, 10, 0).toUtc().toIso8601String(),
              value: '${50000 - i * 100}.0',
              notes: 'Trip log entry #$i',
            ),
          },
      ];
      final server = FakeServer(signedIn: true, vehicles: [avanza, xsr], records: many)
        ..attachments = [attachment('att-12', 'ticket-12.jpg', vehicle: 'a', record: 'r-12', size: 1024)]
        ..contents['att-12'] = receipt;

      final container = await launch(tester, server, at: '/history', now: _now);

      // Filter by query "Trip log" so filter state is non-empty too.
      await tester.enterText(find.byType(TextField), 'Trip log');
      await settle(tester);

      // Scroll down to entry #12 and ensure it is centered in view before opening.
      final listView = find.byType(ListView);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: listView, matching: find.byType(Scrollable)).first,
      );
      final targetRow = find.widgetWithText(RecordRow, 'Trip log entry #12');
      await tester.dragUntilVisible(targetRow, listView, const Offset(0, -250));
      await tester.ensureVisible(targetRow);
      await settle(tester);
      final offsetBefore = scrollable.position.pixels;
      expect(offsetBefore, greaterThan(200));

      // Open entry #12 -> open receipt -> navigate back twice.
      await tester.tap(targetRow);
      await settle(tester);
      expect(find.text('ticket-12.jpg'), findsOneWidget);
      await tapVisible(tester, find.text('ticket-12.jpg'));
      await showPhotos(tester);
      expect(find.byType(Image), findsOneWidget);

      await browser.back();
      expect(find.text('ticket-12.jpg'), findsOneWidget);
      await browser.back();
      expect(browser.address, '/history');

      // Both scroll position and filter state must be restored!
      final offsetAfter = tester
          .state<ScrollableState>(find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first)
          .position
          .pixels;
      expect(offsetAfter, closeTo(offsetBefore, 0.5));
      expect(find.text('Trip log entry #12'), findsOneWidget);
      expect(container.read(historyFilterProvider).query, 'Trip log');
    });

    testWidgets('programmatic historyFilterProvider drill-down from Home opens pre-filtered History', (tester) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza, xsr, _vario160, ioniq, vario],
        records: _multiYearRecords(),
      );
      final container = await launch(tester, server, at: '/', now: _now);

      // Simulate a Stats/Home drill-down: Avanza + Maintenance/Repair + 2026 date range.
      container
          .read(historyFilterProvider.notifier)
          .apply(
            vehicleId: 'a',
            updateVehicle: true,
            maintenanceCategories: {VisitCategory.repair},
            startDate: DateTime(2026, 1, 1),
            endDate: DateTime(2026, 12, 31),
          );
      container.read(routerProvider).go(Routes.history);
      await settle(tester);

      expect(find.byType(HistoryScreen), findsOneWidget);
      expect(container.read(vehicleChoiceProvider), 'a');
      expect(find.byType(RecordRow), findsOneWidget);
      expect(find.text('Brake pad replacement'), findsOneWidget);
      expect(find.text('Rp\u00a0650,000'), findsNWidgets(2));
    });

    testWidgets('wide viewport renders dense table with Vehicle column for All vehicles and omits it for one vehicle', (
      tester,
    ) async {
      final server = FakeServer(
        signedIn: true,
        vehicles: [avanza, xsr, _vario160, ioniq, vario],
        records: _multiYearRecords(),
      )..attachments = [attachment('rec-img', 'workshop-receipt.jpg', vehicle: 'x', record: 'm-dec-xsr', size: 2048)];
      await launch(tester, server, at: '/history', size: const Size(1180, 720), now: _now);

      // All vehicles table includes the Vehicle column header.
      expect(find.byType(HistoryTableHeader), findsWidgets);
      expect(find.text('Date'), findsWidgets);
      expect(find.text('Vehicle'), findsWidgets);
      expect(find.text('Type / Summary'), findsWidgets);
      expect(find.text('Odometer / Qty'), findsWidgets);
      expect(find.text('Status / Files'), findsWidgets);
      expect(find.text('Recorded amount'), findsWidgets);
      expect(find.text('1 file'), findsOneWidget);

      // Switch to a single vehicle (Avanza) -> Vehicle column is omitted.
      await tapVisible(tester, find.widgetWithText(TextButton, 'All vehicles').first);
      await tapVisible(tester, find.descendant(of: find.byType(BottomSheet), matching: find.text('Avanza')));
      expect(find.byType(HistoryTableHeader), findsWidgets);
      expect(find.text('Vehicle'), findsNothing);
      expect(find.text('Date'), findsWidgets);
    });

    testWidgets('sparse fixture with two costless visits per year never displays zero spending', (tester) async {
      final sparse = [
        {
          ...readingRecord('s1', vehicle: 'a', at: local(12, 10, 9, 0)),
          'record_type': 'maintenance',
          'reading': null,
          'description': 'Annual inspection',
          'total_amount': null,
          'currency': '',
          'maintenance': {'category': 'service', 'workshop': 'Local shop'},
        },
        {
          ...readingRecord('s2', vehicle: 'a', at: local(6, 5, 11, 0)),
          'record_type': 'maintenance',
          'reading': null,
          'description': 'Wiper blades',
          'total_amount': null,
          'currency': '',
          'maintenance': {'category': 'service', 'workshop': ''},
        },
      ];
      final server = FakeServer(signedIn: true, vehicles: [avanza], records: sparse);
      await launch(tester, server, at: '/history', now: _now);

      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('June 2026'), findsOneWidget);
      expect(find.byType(RecordRow), findsNWidgets(2));
      expect(find.text('Recorded spending'), findsNothing);
      expect(find.text('Rp\u00a00'), findsNothing);
    });
  });
}
