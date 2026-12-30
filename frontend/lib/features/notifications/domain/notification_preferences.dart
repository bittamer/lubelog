import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart' as page;
import '../../../app/preferences.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../care/domain/cue.dart';
import '../../care/domain/due.dart';
import '../../care/domain/reminders.dart';
import '../../vehicles/domain/vehicles.dart';
import '../data/notification_repository.dart';

/// What the signed-in account wants to hear about. Starts with this device's copy, so the count on
/// Care is right without a connection. Only the server changes it.
final notificationPreferencesProvider = AsyncNotifierProvider.autoDispose
    .family<NotificationPreferencesController, NotificationPreferences, String>(NotificationPreferencesController.new);

class NotificationPreferencesController extends AsyncNotifier<NotificationPreferences> {
  NotificationPreferencesController(this._accountId);
  final String _accountId;
  int _changes = 0;

  /// The name of the copy in this browser. Signing out forgets it.
  static const copy = 'notifications';

  NotificationRepository get _repository => ref.read(notificationRepositoryProvider);

  @override
  Future<NotificationPreferences> build() async => _kept() ?? _keep(await _repository.preferences());

  /// Pick up changes from another device. Throws [ApiFailure] without an answer, and then changes
  /// nothing.
  Future<void> refresh() async {
    final before = _changes;
    final answer = await _repository.preferences();
    // An answer from before a change made here would undo it on the screen.
    if (ref.mounted && before == _changes) state = AsyncData(_keep(answer));
  }

  /// Save [changes], named as the API spells them, with the language and time zone messages use.
  Future<void> change(Map<String, Object?> changes) => _apply(
    () => _repository.change({
      ...changes,
      'language': ref.read(languageProvider).languageCode,
      'time_zone': ?page.timeZone,
    }),
  );

  Future<void> newTopic() => _apply(_repository.newTopic);

  Future<void> _apply(Future<NotificationPreferences> Function() change) async {
    final answer = await change();
    if (!ref.mounted) return;
    _changes++;
    state = AsyncData(_keep(answer));
  }

  NotificationPreferences? _kept() {
    try {
      final kept = page.readPreference(own(_accountId, copy));
      return kept == null ? null : NotificationPreferences.fromJson(jsonDecode(kept) as Map<String, Object?>);
    } on Object {
      return null; // From another version of the app.
    }
  }

  NotificationPreferences _keep(NotificationPreferences now) {
    // Whoever knows the topic can read the messages, so it stays out of the browser's storage.
    if (ref.mounted && ref.read(keepsCopiesProvider)) {
      page.savePreference(own(_accountId, copy), jsonEncode({...now.toJson(), 'ntfy_topic': ''}));
    }
    return now;
  }
}

extension Coverage on NotificationPreferences {
  bool covers(String vehicleId) => allVehicles || vehicleIds.contains(vehicleId);
}

/// The same, or null while nobody knows them. Without an answer or a copy the defaults hold.
final chosenNotificationsProvider = Provider.autoDispose<NotificationPreferences?>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return null;
  final chosen = ref.watch(notificationPreferencesProvider(account));
  return chosen.value ?? (chosen.hasError ? _defaults : null);
});

const _defaults = NotificationPreferences(
  countInApp: true,
  allVehicles: true,
  vehicleIds: [],
  odometerDays: null,
  odometerFrom: null,
  ntfyAvailable: false,
  ntfyServer: '',
  ntfyEnabled: false,
  ntfyTopic: '',
  ntfyFailing: false,
  language: MessageLanguage.en,
  timeZone: 'UTC',
);

/// How many things need attention and how urgent the first is, for the count on Care. Null when
/// there is nothing to show. Snoozed and paused work is left out, as in every cue.
final careCountProvider = Provider.autoDispose<({int count, DueStatus status})?>((ref) {
  final chosen = ref.watch(chosenNotificationsProvider);
  if (chosen == null || !chosen.countInApp) return null;
  final cue = CareCue.of((ref.watch(careProvider) ?? const []).where((item) => chosen.covers(item.vehicle.id)));
  return cue == null || !cue.urgent ? null : (count: cue.attention, status: cue.item.due.status);
});

/// Active vehicles in the order of the selector, each with whether it is chosen.
final followedVehiclesProvider = Provider.autoDispose<Map<Vehicle, bool>>((ref) {
  final chosen = ref.watch(chosenNotificationsProvider);
  return {for (final vehicle in ref.watch(vehiclesProvider)) vehicle: chosen?.vehicleIds.contains(vehicle.id) ?? false};
});
