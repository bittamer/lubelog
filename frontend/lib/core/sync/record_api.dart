import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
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

  Future<ChangePage> changes(String garageId, String? cursor) => ApiFailure.guard(() async {
    final page = await _api.records.listChanges(garageId: garageId, cursor: cursor);
    if (page.garageId != garageId ||
        page.records.any((r) => r.garageId != garageId) ||
        page.cursor.isEmpty ||
        (page.more && page.cursor == cursor)) {
      throw const ApiFailure(ApiFailure.unreachable);
    }
    return page;
  });

  /// The complete history of one vehicle, archived or not.
  Future<List<TimelineRecord>> ofVehicle(String garageId, String vehicleId) => ApiFailure.guard(() async {
    final records = (await _api.records.listRecords(garageId: garageId, vehicleId: vehicleId)).records;
    if (records.any((r) => r.garageId != garageId || r.vehicleId != vehicleId)) {
      throw const ApiFailure(ApiFailure.unreachable);
    }
    return records;
  });

  /// How many records every vehicle has, by month on this device's calendar.
  Future<HistorySummary> summary(String garageId) =>
      ApiFailure.guard(() => _api.records.summarizeHistory(garageId: garageId, timeZone: timeZone));

  Future<void> remove(LocalRecord record) => ApiFailure.guard(
    () => _api.records.deleteRecord(garageId: record.garageId, recordId: record.serverId!, version: record.version!),
  );

  Future<TimelineRecord> replace(LocalRecord record) => _send(record, correction: true);

  /// Send a record. The answer is the same for the first time and for a repeat. Anything but a
  /// complete answer about this very record counts as none.
  ///
  /// The generated call takes only the first success status in the contract, and this one has two:
  /// 201 when the record is new and 200 when the server already had it.
  Future<TimelineRecord> sendRecord(LocalRecord record) => _send(record, correction: false);

  /// Where to send [record], and what. The queue must not stop at one that cannot be written this way.
  static (String, Map<String, Object?>) _request(LocalRecord record) {
    final fuel = record.fuel, expense = record.expense, note = record.note;
    final completes = switch (record.completes) {
      final named? => CompletesRequest(
        doneOn: named.doneOn,
        reminderIds: [for (final row in named.reminders) row.reminderId],
      ),
      null => null,
    };
    return switch (RecordType.fromJson(record.recordType)) {
      RecordType.note => (
        'notes',
        NewNoteRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          notes: record.notes,
          note: NoteRequest(tags: note!.tags, relatedId: note.relatedId),
          reading: record.enteredValue == null
              ? null
              : VisitReadingRequest(
                  enteredValue: record.enteredValue!,
                  enteredUnit: ReadingUnit.fromJson(record.enteredUnit!.name),
                ),
        ).toJson(),
      ),
      RecordType.maintenance => (
        'maintenance',
        NewMaintenanceRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          description: record.description,
          notes: record.notes,
          totalAmount: record.totalAmount,
          currency: record.currency,
          completes: completes,
          maintenance: MaintenanceRequest.fromJson(jsonDecode(record.maintenanceJson!) as Map<String, Object?>),
          reading: record.enteredValue == null
              ? null
              : VisitReadingRequest(
                  enteredValue: record.enteredValue!,
                  enteredUnit: ReadingUnit.fromJson(record.enteredUnit!.name),
                ),
        ).toJson(),
      ),
      RecordType.fuel => (
        'fuel',
        NewFuelRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          notes: record.notes,
          totalAmount: record.totalAmount,
          currency: record.currency,
          fuel: FuelRequest.fromJson(fuel!.toJson()),
          reading: record.enteredValue == null
              ? null
              : LinkedReadingRequest(
                  enteredValue: record.enteredValue!,
                  enteredUnit: ReadingUnit.fromJson(record.enteredUnit!.name),
                ),
        ).toJson(),
      ),
      RecordType.charging => (
        'charging',
        NewChargingRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          charging: ChargingRequest.fromJson(jsonDecode(record.chargingJson!) as Map<String, Object?>),
          totalAmount: record.totalAmount,
          currency: record.currency,
          reading: record.enteredValue == null
              ? null
              : SessionReadingRequest(
                  enteredValue: record.enteredValue!,
                  enteredUnit: ReadingUnit.fromJson(record.enteredUnit!.name),
                ),
          notes: record.notes,
        ).toJson(),
      ),
      RecordType.expense => (
        'expenses',
        NewExpenseRequest(
          clientId: record.clientId,
          vehicleId: record.vehicleId,
          occurredAt: record.occurredAt,
          totalAmount: record.totalAmount!,
          currency: record.currency,
          completes: completes,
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
  }

  Future<TimelineRecord> _send(LocalRecord record, {required bool correction}) => ApiFailure.guard(() async {
    final (String, Map<String, Object?>) request;
    try {
      request = _request(record);
    } on Object {
      // Nothing was sent. Asking again would not change what is stored.
      throw const ApiFailure(ApiFailure.invalid);
    }
    final (path, data) = request;
    final expense = record.expense, note = record.note;
    final TimelineRecord answer;
    if (correction) {
      // The generated call leaves out nulls. Here a null takes back what the record completed, and
      // leaving it out would keep it.
      final completing = record.maintenanceJson != null || record.expenseJson != null;
      final response = await _dio.put<Map<String, Object?>>(
        '/api/v1/garages/${record.garageId}/records/${record.serverId}/',
        queryParameters: {'version': record.version},
        data: {
          record.recordType: {...data, if (completing && record.completes == null) 'completes': null},
        },
      );
      answer = TimelineRecord.fromJson(response.data!);
      if (answer.id != record.serverId || answer.version != record.version! + 1) {
        throw const ApiFailure(ApiFailure.unreachable);
      }
    } else {
      final response = await _dio.post<Map<String, Object?>>(
        '/api/v1/garages/${record.garageId}/records/$path/',
        data: data,
      );
      answer = TimelineRecord.fromJson(response.data!);
    }
    if (answer.clientId != record.clientId ||
        answer.garageId != record.garageId ||
        answer.vehicleId != record.vehicleId ||
        answer.recordType.value != record.recordType ||
        (answer.note == null) != (note == null) ||
        (note != null &&
            (answer.notes != record.notes ||
                answer.note?.relatedId != note.relatedId ||
                !listEquals(answer.note?.tags ?? const [], note.tags ?? const []) ||
                answer.occurredAt != record.occurredAt ||
                answer.reading?.enteredUnit.value != record.enteredUnit?.name ||
                (answer.reading != null &&
                    record.enteredValue != null &&
                    Decimal.parse(answer.reading!.enteredValue) != Decimal.parse(record.enteredValue!)))) ||
        (answer.fuel == null) != (record.fuelJson == null) ||
        (answer.charging == null) != (record.chargingJson == null) ||
        (answer.maintenance == null) != (record.maintenanceJson == null) ||
        (answer.reading == null) != (record.enteredValue == null) ||
        (answer.expense == null) != (expense == null) ||
        !sameCompletion(answer.completes, record.completes) ||
        answer.currency != record.currency ||
        (answer.totalAmount == null ? null : Decimal.parse(answer.totalAmount!)) !=
            (record.totalAmount == null ? null : Decimal.parse(record.totalAmount!)) ||
        (expense != null && (answer.expense?.category != expense.category || answer.expense?.label != expense.label))) {
      throw const ApiFailure(ApiFailure.unreachable);
    }
    return answer;
  });
}
