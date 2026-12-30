import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';

final careRepositoryProvider = Provider((ref) => CareRepository(ref.watch(apiProvider), ref.watch(dioProvider)));

/// Reminder calls. Every failure is an [ApiFailure].
class CareRepository {
  const CareRepository(this._api, this._dio);
  final OdometrixApi _api;
  final Dio _dio;

  /// Everything still to do for active vehicles.
  Future<List<Reminder>> all(String garageId) => ApiFailure.guard(() async {
    final reminders = (await _api.care.listReminders(garageId: garageId)).reminders;
    if (reminders.any((reminder) => reminder.garageId != garageId)) throw const ApiFailure(ApiFailure.unreachable);
    return reminders;
  });

  /// Sending the same request again returns the reminder it already made. The generated call takes
  /// only one success status, and this one has two.
  Future<Reminder> create(String garageId, NewReminderRequest reminder) => ApiFailure.guard(() async {
    final response = await _dio.post<Map<String, Object?>>(
      '/api/v1/garages/$garageId/reminders/',
      data: reminder.toJson(),
    );
    return Reminder.fromJson(response.data!);
  });

  Future<Reminder> replace(Reminder seen, ReminderDetailsRequest details) => ApiFailure.guard(
    () => _api.care.replaceReminder(garageId: seen.garageId, reminderId: seen.id, version: seen.version, body: details),
  );

  Future<Reminder> snooze(Reminder seen, String? until) => ApiFailure.guard(
    () => _api.care.snoozeReminder(
      garageId: seen.garageId,
      reminderId: seen.id,
      version: seen.version,
      body: SnoozeRequest(until: until),
    ),
  );

  Future<Reminder> pause(Reminder seen, {required bool paused}) => ApiFailure.guard(
    () => _api.care.pauseReminder(
      garageId: seen.garageId,
      reminderId: seen.id,
      version: seen.version,
      body: PauseRequest(paused: paused),
    ),
  );

  Future<void> complete(Reminder seen) => ApiFailure.guard(
    () => _api.care.completeReminder(garageId: seen.garageId, reminderId: seen.id, version: seen.version),
  );

  Future<void> delete(Reminder seen) => ApiFailure.guard(
    () => _api.care.deleteReminder(garageId: seen.garageId, reminderId: seen.id, version: seen.version),
  );
}
