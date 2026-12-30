import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';

final notificationRepositoryProvider = Provider(
  (ref) => NotificationRepository(ref.watch(apiProvider), ref.watch(dioProvider)),
);

/// Notification calls. Every failure is an [ApiFailure].
class NotificationRepository {
  const NotificationRepository(this._api, this._dio);
  final OdometrixApi _api;
  final Dio _dio;

  Future<NotificationPreferences> preferences() => ApiFailure.guard(_api.notifications.getNotificationPreferences);

  /// Change only what [changes] names, as the API spells it. The generated request leaves out every
  /// null, and null is how the odometer prompt is turned off.
  Future<NotificationPreferences> change(Map<String, Object?> changes) => ApiFailure.guard(() async {
    final response = await _dio.patch<Map<String, Object?>>('/api/v1/notifications/preferences/', data: changes);
    return NotificationPreferences.fromJson(response.data!);
  });

  Future<NotificationPreferences> newTopic() => ApiFailure.guard(_api.notifications.replaceNtfyTopic);
}
