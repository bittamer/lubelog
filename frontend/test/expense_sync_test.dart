import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/api/api_failure.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/local_database.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/features/capture/domain/expense.dart';

import 'support.dart';

void main() {
  const garage = '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002';
  final at = DateTime.utc(2026, 12, 14, 1, 20);
  final amount = Decimal.parse('99999999999999.123');
  const detail = Expense(category: ExpenseCategory.other, label: 'Ferry');
  final entry = NewExpense(
    clientId: 'one',
    garageId: garage,
    vehicleId: 'x',
    occurredAt: at,
    currency: 'KWD',
    totalAmount: amount,
    expense: detail,
    value: Decimal.fromInt(25),
    km: Decimal.fromInt(25),
    unit: DistanceUnit.km,
  );
  final answer = {
    ...readingRecord('one', value: '25.0'),
    'record_type': 'expense',
    'expense': detail.toJson(),
    'total_amount': '$amount',
    'currency': 'KWD',
  };

  test('the receipt and payment survive restart and wait together for a matching answer', () async {
    final storage = FakeStorage();
    final before = LocalStore(storage.open, 'sari');
    final files = AttachmentStore(before, storage.openFiles('sari'), budget: 250);
    final pdf = NewFile(name: 'ferry.pdf', kind: AttachmentKind.pdf, bytes: smallPdf);
    await files.addRecord(entry, [pdf]);
    await before.close();

    final store = LocalStore(storage.open, 'sari');
    addTearDown(store.close);
    final server = FakeServer(signedIn: true);
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost', headers: {'X-CSRFToken': 'token-0'}))
      ..httpClientAdapter = server;
    final engine = syncEngine(store, storage, dio);
    final [pending] = await store.waiting(refused: false);
    expect(entry.matches(pending), isTrue);
    server.refusals['POST expenses'] = (200, {...answer, 'total_amount': '0'});
    await expectLater(engine.push(), throwsA(isA<ApiFailure>()));
    expect(server.uploads, isEmpty);
    expect((await store.waiting(refused: false)).single.totalAmount, '$amount');
    server.refusals['POST expenses'] = (200, answer);
    await engine.push();
    expect(server.readings.first, server.readings.last);
    expect(server.readings.first['reading'], {'entered_value': '25', 'entered_unit': 'km'});
    expect(server.uploads.single.fields['record_client_id'], 'one');
    final [saved] = await store.watchRecords(garage).first;
    expect(saved.syncStatus, SyncStatus.synced);
    expect(saved.expense?.label, 'Ferry');
    expect(entry.matches(saved), isTrue);
  });

  test('frequent choices rank category and label together, for this vehicle only', () async {
    final storage = FakeStorage(), store = LocalStore(storage.open, 'sari');
    addTearDown(store.close);
    final server = FakeServer(signedIn: true);
    server.records = [
      for (final (id, category, label, vehicle) in [
        ('one', 'tolls', '', 'x'),
        ('two', 'other', 'Ferry', 'x'),
        ('three', 'other', 'Ferry', 'x'),
        ('four', 'parking', '', 'a'),
        ('five', 'other', 'Bridge', 'x'),
      ])
        {
          ...answer,
          'client_id': id,
          'vehicle_id': vehicle,
          'expense': {'category': category, 'label': label},
        },
    ];
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = server;
    await syncEngine(store, storage, dio).pull(garage);
    final ranked = frequentExpenses(await store.watchRecords(garage).first, 'x');
    expect(ranked.first.label, 'Ferry');
    expect(ranked.map((item) => item.label), unorderedEquals(['', 'Ferry', 'Bridge']));
  });
}
