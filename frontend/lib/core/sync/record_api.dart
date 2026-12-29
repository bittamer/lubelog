import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform/page.dart';
import '../api/api_failure.dart';
import '../api/generated/odometrix_api.dart';
import '../api/transport.dart';
import '../storage/local_database.dart';
import '../storage/local_store.dart';

final recordApiProvider = Provider((ref) => RecordApi(ref.watch(apiProvider), ref.watch(dioProvider)));

/// Record calls. Every failure is an [ApiFailure].
class RecordApi {
  const RecordApi(this._api, this._dio);
  final OdometrixApi _api;
  final Dio _dio;

  /// The complete history of every active vehicle.
  Future<List<TimelineRecord>> active(String garageId) =>
      ApiFailure.guard(() async => (await _api.records.listRecords(garageId: garageId, activeOnly: true)).records);

  /// The complete history of one vehicle, archived or not.
  Future<List<TimelineRecord>> ofVehicle(String garageId, String vehicleId) =>
      ApiFailure.guard(() async => (await _api.records.listRecords(garageId: garageId, vehicleId: vehicleId)).records);

  /// How many records every vehicle has, by month on this device's calendar.
  Future<HistorySummary> summary(String garageId) =>
      ApiFailure.guard(() => _api.records.summarizeHistory(garageId: garageId, timeZone: timeZone));

  /// Send a record. The answer is the same for the first time and for a repeat. Anything but a
  /// complete answer about this very record counts as none.
  ///
  /// The generated call takes only the first success status in the contract, and this one has two:
  /// 201 when the record is new and 200 when the server already had it.
  Future<TimelineRecord> sendRecord(LocalRecord record) => ApiFailure.guard(() async {
    final expense = record.expense;
    final (path, data) = switch (RecordType.fromJson(record.recordType)) {
      RecordType.expense => (
        'expenses',
        NewExpenseRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          totalAmount: record.totalAmount!,
          currency: record.currency,
          expense: ExpenseRequest(category: expense!.category, label: expense.label),
          reading: record.enteredValue == null
              ? null
              : ExpenseReadingRequest(
                  enteredValue: record.enteredValue!,
                  enteredUnit: ReadingUnit.fromJson(record.enteredUnit!.name),
                ),
          notes: record.notes,
        ).toJson(),
      ),
      RecordType.reading => (
        'readings',
        NewReadingRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          enteredValue: record.enteredValue!,
          enteredUnit: ReadingUnit.fromJson(record.enteredUnit!.name),
          meterChange: record.meterChange,
          meterEndValue: record.meterEnd,
          notes: record.notes,
        ).toJson(),
      ),
    };
    final response = await _dio.post<Map<String, Object?>>(
      '/api/v1/garages/${record.garageId}/records/$path/',
      data: data,
    );
    final answer = TimelineRecord.fromJson(response.data!);
    if (answer.clientId != record.clientId ||
        answer.garageId != record.garageId ||
        answer.vehicleId != record.vehicleId ||
        answer.recordType.value != record.recordType ||
        (expense != null &&
            (answer.expense?.category != expense.category ||
                answer.expense?.label != expense.label ||
                answer.currency != record.currency ||
                Decimal.parse(answer.totalAmount!) != Decimal.parse(record.totalAmount!) ||
                (answer.reading == null) != (record.enteredValue == null)))) {
      throw const ApiFailure(ApiFailure.unreachable);
    }
    return answer;
  });
}
