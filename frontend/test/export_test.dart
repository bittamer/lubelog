import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/design/controls.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/generated/strings.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/capture/domain/charging.dart';
import 'package:odometrix/features/capture/domain/expense.dart';
import 'package:odometrix/features/capture/domain/maintenance.dart';
import 'package:odometrix/features/export/domain/export_selection.dart';
import 'package:odometrix/features/history/domain/history_filter.dart';
import 'package:odometrix/features/statistics/domain/spend.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart';
import 'package:odometrix/features/statistics/domain/stats_providers.dart';
import 'package:odometrix/features/sync/domain/sync_controller.dart';
import 'package:odometrix/features/vehicles/domain/vehicles.dart';

import 'support.dart';

typedef _Json = Map<String, Object?>;

final _examples = jsonDecode(File('../fixtures/calculations/export_selection.json').readAsStringSync()) as _Json;
final _now = DateTime(2026, 12, 29, 14, 5);
const _garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';

List<_Json> _list(Object? value) => (value as List<Object?>? ?? const []).cast<_Json>();
Set<String> _words(Object? value) => {...(value as List<Object?>? ?? const []).cast<String>()};

/// The records of the shared examples as a device keeps them, newest first. Their noon in UTC is the
/// same day in the zones these tests run in.
List<LocalRecord> _records() => [
  for (final row in _list(_examples['records']).reversed)
    LocalRecord(
      garageId: _garage,
      clientId: row['id']! as String,
      vehicleId: row['vehicle']! as String,
      recordType: row['type']! as String,
      occurredAt: DateTime.parse(row['at']! as String),
      description: row['description'] as String? ?? '',
      notes: row['notes'] as String? ?? '',
      totalAmount: row['amount'] as String?,
      currency: row['amount'] == null ? '' : row['currency'] as String? ?? 'IDR',
      fuelJson: _detail(row['fuel'], {'unit_price': null, 'missed': false, 'calculated': 'none'}),
      chargingJson: _detail(row['charging'], const {}),
      maintenanceJson: _detail(row['maintenance'], const {}),
      expenseJson: _detail(row['expense'], const {}),
      noteJson: _detail(row['note'], const {'related_id': null}),
      meterChange: MeterChange.none,
      syncStatus: SyncStatus.synced,
      attempts: 0,
      createdLocalAt: DateTime.parse(row['at']! as String),
    ),
];

String? _detail(Object? detail, _Json more) => detail == null ? null : jsonEncode({...more, ...detail as _Json});

final Map<String, Vehicle> _vehicles = {
  for (final row in _list(_examples['vehicles']))
    row['id']! as String: Vehicle.fromJson(
      vehicle(
        row['id']! as String,
        row['name']! as String,
        more: {'purchased_at': row['purchased_at'], 'archived_at': row['archived_at']},
      ),
    ),
};

Finder _action(String kind) => find.byKey(ValueKey('export-$kind'));
Finder get _open => iconButton(SignalIcons.save);
String _text(String name) => utf8.decode(page.savedCopies[name]!.sublist(3));

void main() {
  group('The server and the app choose the same records:', () {
    for (final example in _list(_examples['history'])) {
      test('${example['name']}', () async {
        final strings = await Strings.delegate.load(Locale(example['language'] as String? ?? 'en'));
        DateTime? day(String name) => example[name] == null ? null : DateTime.parse(example[name]! as String);
        final vehicleId = example['vehicle'] as String?;
        final filter = HistoryFilter(
          query: example['search'] as String? ?? '',
          types: {for (final value in _words(example['types'])) RecordType.fromJson(value)},
          maintenanceCategories: {
            for (final value in _words(example['maintenance_categories'])) VisitCategory.fromJson(value),
          },
          expenseCategories: {
            for (final value in _words(example['expense_categories'])) ExpenseCategory.fromJson(value),
          },
          tags: _words(example['tags']),
          fuelGrade: example['fuel_grade'] as String?,
          datePreset: day('start') == null && day('end') == null ? HistoryDatePreset.all : HistoryDatePreset.custom,
          startDate: day('start'),
          endDate: day('end'),
        );
        final shown = [
          for (final record in _records())
            if (filter.matches(
              record,
              now: _now,
              effectiveVehicleId: vehicleId,
              // As History does it: the vehicle's name only while it shows all of them.
              extraSearchTerms: [
                if (vehicleId == null) _vehicles[record.vehicleId]!.name,
                if (record.visit case final visit?) visitKind(visit.category, strings),
                if (record.expense case final expense?) expense.category.nameIn(strings),
                if (record.session case final session?) session.location.label(strings),
              ],
            ))
              record.clientId,
        ];
        expect(shown, example['expected']);
      });
    }

    for (final example in _list(_examples['costs'])) {
      test('costs, ${example['name']}', () {
        final span = example['start'] == null
            ? null
            : DateSpan(CalendarDate.parse(example['start']! as String), CalendarDate.parse(example['end']! as String));
        final scope = {
          for (final entry in _vehicles.entries)
            if (example['active_only'] != true || entry.value.archivedAt == null) entry.key: entry.value,
        };
        final report = SpendReport(_records(), scope, _examples['currency']! as String, span);
        Map<String, Decimal> amounts(Object? json) => {
          for (final entry in (json! as _Json).entries) entry.key: Decimal.parse(entry.value! as String),
        };
        expect([report.span!.start.iso, report.span!.end.iso], example['span']);
        expect([for (final cost in report.costs.values) cost?.toString()], example['costs']);
        expect(
          {for (final group in report.periods.values) ...group.records.map((r) => r.clientId)},
          {...(example['expected']! as List<Object?>)},
        );
        expect({for (final e in report.vehicles.entries) e.key: e.value.amount}, amounts(example['vehicles']));
        expect({
          for (final e in report.categories.entries) e.key.expense?.value ?? e.key.kind: e.value.amount,
        }, amounts(example['categories']));
        expect([for (final group in report.periods.values) group.amount.toString()], example['periods']);
        expect(report.otherCurrency, example['other_currency']);
      });
    }
  });

  test('a file name says what is inside and holds no path', () {
    expect(exportName('history'), 'odometrix-history.csv');
    expect(
      exportName('costs', vehicle: '../Ibu "Avanza" / 2022', start: '2026-07-01', end: '2026-12-30'),
      'odometrix-costs-ibu-avanza-2022-2026-07-01-2026-12-30.csv',
    );
    expect(exportName('history', vehicle: '🚗', end: '2026-12-30'), 'odometrix-history-until-2026-12-30.csv');
    expect(exportName('history', vehicle: 'x' * 80), 'odometrix-history-${'x' * 40}.csv');
  });

  group('History', () {
    FakeServer server() => FakeServer(
      signedIn: true,
      vehicles: [avanza, xsr, vario],
      records: [
        readingRecord('one', vehicle: 'a', at: local(12, 14, 8, 20), value: '48612.0', notes: 'Monthly check'),
        readingRecord('two', at: local(12, 15, 8, 20)),
      ],
    );

    testWidgets('saves what is selected and prints the same', (tester) async {
      page.timeZone = 'Asia/Jakarta';
      addTearDown(() => page.timeZone = null);
      final fake = server();
      final container = await launch(tester, fake, at: '/history', now: _now);
      container
          .read(historyFilterProvider.notifier)
          .apply(
            vehicleId: 'a',
            updateVehicle: true,
            query: 'check & balance',
            types: {RecordType.reading, RecordType.maintenance},
            maintenanceCategories: {VisitCategory.repair},
            tags: {'brakes', 'a,b'},
            fuelGrade: 'RON 92',
            datePreset: HistoryDatePreset.last6Months,
          );
      await settle(tester);
      await tapVisible(tester, _open);
      expect(container.read(historyFilterProvider).types, hasLength(2));
      expect(find.text('Avanza'), findsWidgets);
      expect(find.text('Jul 1, 2026 – Dec 29, 2026'), findsOneWidget);
      expect(
        find.text('Odometer · Maintenance · Repair · #brakes · #a,b · RON 92 · “check & balance”'),
        findsOneWidget,
      );

      await tapVisible(tester, _action('records'));
      const name = 'odometrix-history-avanza-2026-07-01-2026-12-29.csv';
      expect(find.text('Saved $name'), findsOneWidget);
      // Excel needs the mark at the start to read anything but English.
      expect(page.savedCopies[name]!.take(3), [0xef, 0xbb, 0xbf]);
      expect(_text(name), fake.exported);
      final asked = fake.exports.single;
      expect(asked.path, '/api/v1/garages/$_garage/exports/history/');
      final wanted = {
        'vehicle_id': ['a'],
        'search': ['check & balance'],
        'types': ['reading', 'maintenance'],
        'maintenance_categories': ['repair'],
        'tags': ['brakes', 'a,b'],
        'fuel_grade': ['RON 92'],
        'start': ['2026-07-01'],
        'end': ['2026-12-29'],
        'time_zone': ['Asia/Jakarta'],
        'language': ['en'],
      };
      expect(asked.queryParametersAll, wanted);

      await tapVisible(tester, _action('print'));
      final printed = Uri.parse(page.openedLinks.single);
      expect(printed.path, '/print/garages/$_garage/history/');
      expect(printed.queryParametersAll, {
        ...wanted,
        'theme': ['dark'],
      });
    });

    testWidgets('exports the whole garage without filters', (tester) async {
      final fake = server();
      await launch(tester, fake, at: '/history/export', now: _now, saved: {'language': 'id', 'theme': 'system'});
      expect(find.text('Ekspor atau cetak'), findsOneWidget);
      expect(find.text('Semua kendaraan'), findsWidgets);
      expect(find.text('Tidak ada'), findsOneWidget);
      await tapVisible(tester, _action('records'));
      expect(fake.exports.single.queryParametersAll, {
        'language': ['id'],
      });
      await tapVisible(tester, _action('print'));
      expect(Uri.parse(page.openedLinks.single).queryParameters, {'language': 'id'});
    });

    testWidgets('an archived vehicle exports its own filters', (tester) async {
      final fake = server()..records.add(readingRecord('old', vehicle: 'v', at: local(6, 1, 8, 0), notes: 'Sold soon'));
      final container = await launch(tester, fake, at: '/vehicles/v/history', now: _now);
      container.read(historyFilterProvider.notifier).setQuery('somewhere else');
      await settleUntil(tester, () => find.byType(TextField).evaluate().isNotEmpty);
      await tester.enterText(find.byType(TextField), 'sold');
      await settle(tester);
      await tapVisible(tester, _open);
      await tapVisible(tester, _action('records'));
      expect(fake.exports.single.queryParameters, {'vehicle_id': 'v', 'search': 'sold', 'language': 'en'});
      expect(page.savedCopies.keys.single, 'odometrix-history-vario-125.csv');
    });

    testWidgets('without a match nothing is saved', (tester) async {
      final fake = server()..exported = '"Date"\r\n';
      await launch(tester, fake, at: '/history/export', now: _now);
      await tapVisible(tester, _action('records'));
      expect(find.text('No records match. Nothing was saved.'), findsOneWidget);
      expect(page.savedCopies, isEmpty);
    });

    testWidgets('names changes the server does not have', (tester) async {
      final storage = FakeStorage();
      await saveOffline(storage, '18800');
      final fake = server()..recordsReachable = false;
      final container = await launch(tester, fake, at: '/history/export', now: _now, storage: storage);
      expect(find.textContaining('1 change is still on this device'), findsOneWidget);
      fake.recordsReachable = true;
      unawaited(container.read(syncProvider(container.read(accountIdProvider)!).notifier).sync());
      await settle(tester);
      expect(find.textContaining('still on this device'), findsNothing);
    });

    testWidgets('a failure saves nothing, says so and can be tried again', (tester) async {
      final fake = server();
      await launch(tester, fake, at: '/history/export', now: _now);
      fake.refusals['GET export'] = (500, {'code': 'server_error', 'detail': '', 'field_errors': <String, Object?>{}});
      await tapVisible(tester, _action('records'));
      expect(find.textContaining('The server couldn’t make this file'), findsOneWidget);

      fake.reachable = false;
      await tapVisible(tester, _action('records'));
      expect(find.textContaining('Can’t reach Odometrix. Connect'), findsOneWidget);
      expect(page.savedCopies, isEmpty);

      fake.reachable = true;
      await tapVisible(tester, _action('records'));
      expect(find.byType(Notice), findsNothing);
      expect(page.savedCopies.keys, ['odometrix-history.csv']);
    });

    testWidgets('offline opens no page that cannot load', (tester) async {
      final fake = server();
      final container = await launch(tester, fake, at: '/history/export', now: _now);
      fake.reachable = false;
      unawaited(container.read(syncProvider(container.read(accountIdProvider)!).notifier).sync());
      await settle(tester);
      await tapVisible(tester, _action('print'));
      expect(page.openedLinks, isEmpty);
      expect(find.textContaining('Can’t reach Odometrix. Connect'), findsOneWidget);
    });

    testWidgets('the button is spoken as an action, not as a choice', (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester, server(), at: '/history', now: _now);
      final spoken = tester.getSemantics(find.bySemanticsLabel('Export or print')).getSemanticsData();
      expect(spoken.flagsCollection.isButton, isTrue);
      expect(spoken.flagsCollection.isSelected.toBoolOrNull(), isNot(true));
      semantics.dispose();
    });

    testWidgets('an empty garage has nothing to export', (tester) async {
      await launch(
        tester,
        FakeServer(signedIn: true, vehicles: [avanza]),
        at: '/history',
        now: _now,
      );
      expect(_open, findsNothing);
    });
  });

  group('Stats', () {
    FakeServer server() => FakeServer(
      signedIn: true,
      vehicles: [avanza, xsr],
      records: [
        {
          ...readingRecord('visit', vehicle: 'a', at: local(12, 14, 8, 20)),
          'record_type': 'maintenance',
          'description': 'Oil change',
          'total_amount': '325000.000',
          'currency': 'IDR',
          'maintenance': {'category': 'service', 'workshop': '', 'tags': <String>[], 'items': <Object?>[]},
        },
      ],
    );

    testWidgets('saves the records and the results of a tab in chosen units', (tester) async {
      final fake = server();
      final own = {kept('distance'): 'mi', kept('volume'): 'gallon'};
      final container = await launch(tester, fake, at: '/stats', now: _now, saved: own);
      container.read(statsTabProvider.notifier).choose(StatsTab.costs);
      container.read(statsActiveOnlyProvider.notifier).set(true);
      await settle(tester);
      await tapVisible(tester, _open);
      expect(find.text('Active only').hitTestable(), findsOneWidget);
      expect(find.text('Jul 1, 2026 – Dec 29, 2026').hitTestable(), findsOneWidget);
      await tapVisible(tester, _action('records'));
      await tapVisible(tester, _action('results'));
      final common = {
        'dataset': 'costs',
        'active_only': 'true',
        'period': 'custom',
        'start': '2026-07-01',
        'end': '2026-12-29',
        'task': '',
        'language': 'en',
        'distance_unit': 'mi',
        'volume_unit': 'gallon',
      };
      expect(fake.exports.map((asked) => asked.path).toSet(), {'/api/v1/garages/$_garage/exports/stats/'});
      expect(
        [for (final asked in fake.exports) asked.queryParameters],
        [
          {...common, 'content': 'records'},
          {...common, 'content': 'results'},
        ],
      );
      expect(page.savedCopies.keys, [
        'odometrix-costs-2026-07-01-2026-12-29.csv',
        'odometrix-costs-results-2026-07-01-2026-12-29.csv',
      ]);
    });

    testWidgets('exports only the selected Maintenance bar', (tester) async {
      final fake = server();
      final container = await launch(tester, fake, at: '/stats', now: _now, saved: {kept('stats_period'): 'all_time'});
      container.read(statsTabProvider.notifier).choose(StatsTab.maintenance);
      await settle(tester);
      await tapVisible(tester, find.byKey(const ValueKey('maintenance-bucket-2026-12-14')));
      await tapVisible(tester, _open);
      await tapVisible(tester, _action('records'));
      await tapVisible(tester, _action('results'));
      expect(fake.exports, hasLength(2));
      for (final request in fake.exports) {
        final query = request.queryParameters;
        expect([query['period'], query['start'], query['end']], ['custom', '2026-12-14', '2026-12-14']);
      }
    });

    testWidgets('follows the task chosen under Maintenance', (tester) async {
      final fake = server();
      final container = await launch(tester, fake, at: '/stats', now: _now, saved: {kept('stats_period'): 'all_time'});
      container.read(statsTabProvider.notifier).choose(StatsTab.maintenance);
      await settle(tester);
      await tapVisible(tester, find.byType(DropdownButton<String>));
      await tester.tap(find.text('Oil change').last);
      await settle(tester);
      await tapVisible(tester, _open);
      expect(find.text('All time').hitTestable(), findsOneWidget);
      expect(find.text('Task').hitTestable(), findsOneWidget);
      await tapVisible(tester, _action('results'));
      final asked = fake.exports.single.queryParameters;
      expect([asked['dataset'], asked['period'], asked['task']], ['maintenance', 'all_time', 'oil change']);
      expect(asked.containsKey('start'), isFalse);
      expect(page.savedCopies.keys.single, 'odometrix-maintenance-results.csv');
    });
  });

  /// Compare with export.html in docs/design.
  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    for (final (name, at, size, language) in const [
      ('export-history', '/history', Size(412, 844), 'en'),
      ('export-history-id-280', '/history', Size(280, 900), 'id'),
      ('export-history-wide', '/history', Size(1180, 720), 'en'),
      ('export-stats', '/stats', Size(412, 844), 'en'),
      ('export-stats-id-280', '/stats', Size(280, 900), 'id'),
    ]) {
      testWidgets('$name, ${theme.name}', (tester) async {
        final storage = FakeStorage();
        if (at == '/stats') await saveOffline(storage, '18800');
        final fake = FakeServer(
          signedIn: true,
          vehicles: [avanza, xsr],
          records: [readingRecord('one', vehicle: 'a', at: local(12, 14, 8, 20), value: '48612.0')],
        )..recordsReachable = at != '/stats';
        final saved = {'language': language, 'theme': theme.name};
        final container = await launch(tester, fake, at: at, size: size, saved: saved, storage: storage, now: _now);
        if (at == '/history') {
          container
              .read(historyFilterProvider.notifier)
              .apply(
                vehicleId: 'a',
                updateVehicle: true,
                types: {RecordType.reading},
                datePreset: HistoryDatePreset.last6Months,
              );
          await settle(tester);
        }
        await tapVisible(tester, _open);
        if (at == '/history') await tapVisible(tester, _action('records'));
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name-${theme.name}.png'));
      });
    }
  }
}
