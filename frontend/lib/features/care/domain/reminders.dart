import 'dart:async';
import 'dart:math' show min;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart' hide VehicleDistance;
import '../../../app/preferences.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_store.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../data/care_repository.dart';
import 'completion.dart';
import 'due.dart';

/// Everything the personal garage still has to do. Starts with this device's copy, as the vehicles
/// do. Only the server changes a reminder, so nothing here ever waits to be sent.
final remindersProvider = AsyncNotifierProvider.autoDispose.family<Reminders, List<Reminder>, String>(Reminders.new);

class Reminders extends AsyncNotifier<List<Reminder>> {
  Reminders(this._accountId);
  final String _accountId;
  int _changes = 0;

  CareRepository get _repository => ref.read(careRepositoryProvider);
  LocalStore get _store => ref.read(localStoreProvider(_accountId));

  @override
  Future<List<Reminder>> build() async {
    final garageId = await ref.watch(personalGarageProvider(_accountId).selectAsync((garage) => garage.id));
    if (await _store.reminders(garageId) case final kept?) return kept;
    final reminders = await _repository.all(garageId);
    if (ref.mounted) _keepCopy(garageId, reminders);
    return reminders;
  }

  /// Pick up changes from another device. Throws [ApiFailure] without an answer, and then changes
  /// nothing.
  Future<void> refresh() async {
    final garageId = (await ref.read(personalGarageProvider(_accountId).future)).id;
    if (!ref.mounted) return;
    final before = _changes;
    final reminders = await _repository.all(garageId);
    // An answer from before a change made here would undo it on the screen.
    if (ref.mounted && before == _changes) _show(garageId, reminders);
  }

  void _show(String garageId, List<Reminder> reminders) {
    state = AsyncData(reminders);
    _keepCopy(garageId, reminders);
  }

  void _keepCopy(String garageId, List<Reminder> reminders) {
    if (ref.read(keepsCopiesProvider)) unawaited(_store.keepReminders(garageId, reminders));
  }

  Future<void> create(String garageId, NewReminderRequest reminder) async {
    try {
      _keep(await _repository.create(garageId, reminder));
    } on ApiFailure catch (failure) {
      if (failure.code != 'conflict') rethrow;
      // An earlier try arrived although its answer was lost, and the owner changed the form since.
      await refresh();
      final saved = state.value?.where((other) => other.clientId == reminder.clientId).firstOrNull;
      if (saved == null) rethrow;
      await edit(
        saved,
        ReminderDetailsRequest(
          title: reminder.title,
          notes: reminder.notes,
          dueDate: reminder.dueDate,
          dueOdometer: reminder.dueOdometer,
          repeat: reminder.repeat,
          lastDone: reminder.lastDone,
          warnDays: reminder.warnDays,
          warnDistance: reminder.warnDistance,
          payment: reminder.payment,
        ),
      );
    }
  }

  Future<void> edit(Reminder seen, ReminderDetailsRequest details) =>
      _change(() async => _keep(await _repository.replace(seen, details)));

  /// Pause alerts until the day [until], or end the pause with null.
  Future<void> snooze(Reminder seen, DateTime? until) =>
      _change(() async => _keep(await _repository.snooze(seen, until == null ? null : isoDay(until))));

  /// Stop a schedule from warning anybody, or resume it with the same date and distance.
  Future<void> pause(Reminder seen, {required bool paused}) =>
      _change(() async => _keep(await _repository.pause(seen, paused: paused)));

  /// Done, without any record.
  Future<void> complete(Reminder seen) => _change(() async {
    await _repository.complete(seen);
    _drop(seen);
  });

  Future<void> delete(Reminder seen) => _change(() async {
    try {
      await _repository.delete(seen);
    } on ApiFailure catch (failure) {
      // Already gone, as after a first try whose answer was lost.
      if (failure.code != ApiFailure.notFound) rethrow;
    }
    _drop(seen);
  });

  /// Whoever was refused because of a newer version needs to see it.
  Future<void> _change(Future<void> Function() change) async {
    try {
      await change();
    } on ApiFailure catch (failure, trace) {
      if (ref.mounted && {'stale_reminder', 'vehicle_archived', ApiFailure.notFound}.contains(failure.code)) {
        try {
          await refresh();
        } on ApiFailure {
          // The refusal says more than this one.
        }
      }
      Error.throwWithStackTrace(failure, trace);
    }
  }

  void _keep(Reminder reminder) => _replace(reminder.garageId, reminder.id, reminder);
  void _drop(Reminder reminder) => _replace(reminder.garageId, reminder.id, null);

  void _replace(String garageId, String id, Reminder? now) {
    if (!ref.mounted) return;
    _changes++;
    if (!state.hasValue) {
      // The others are not here yet, and this one alone would pass for all there is.
      ref.invalidateSelf();
      return;
    }
    final reminders = [...state.value!];
    final at = reminders.indexWhere((other) => other.id == id);
    if (at >= 0) reminders.removeAt(at);
    if (now != null) reminders.insert(at < 0 ? reminders.length : at, now);
    _show(garageId, reminders);
  }
}

/// The signed-in account's reminders, or why they are not here yet.
final reminderListProvider = Provider.autoDispose<AsyncValue<List<Reminder>>>((ref) {
  final account = ref.watch(accountIdProvider);
  return account == null ? const AsyncLoading() : ref.watch(remindersProvider(account));
});

enum CareGroup { attention, upcoming, planned, paused }

/// One reminder and how things stand today.
class CareItem {
  const CareItem(this.reminder, this.vehicle, this.due, {required this.snoozed, this.provisional = false});
  final Reminder reminder;
  final Vehicle vehicle;
  final Due due;

  /// Whether its alerts are paused today. It stays as due as it is.
  final bool snoozed;

  /// Whether a record that has yet to sync made it the next one. The server does not have it, so
  /// nothing but another record can change it.
  final bool provisional;

  /// Whether its schedule warns nobody until its owner resumes it. Its date and distance stay.
  bool get paused => reminder.repeat?.pausedAt != null;

  /// Whether the distance cannot count yet, because nobody noted the reading it starts from.
  bool get awaitsReading => reminder.repeat?.distance != null && reminder.dueOdometer == null;

  CareGroup get group => switch (due.status) {
    _ when paused => CareGroup.paused,
    DueStatus.planned => CareGroup.planned,
    DueStatus.onTrack => CareGroup.upcoming,
    _ => CareGroup.attention,
  };

  /// Home and Care use the same order so the highlighted work is easy to find.
  static int mostUrgentFirst(CareItem a, CareItem b) {
    for (final order in [
      (a.snoozed ? 1 : 0).compareTo(b.snoozed ? 1 : 0),
      b.due.status.index.compareTo(a.due.status.index),
      _nearness(a.due).compareTo(_nearness(b.due)),
    ]) {
      if (order != 0) return order;
    }
    return a.reminder.createdAt.compareTo(b.reminder.createdAt);
  }

  /// Rank mixed thresholds by the default warning caps. Unmeasured work comes last.
  static double _nearness(Due due) =>
      min(due.days?.toDouble() ?? double.infinity, due.km == null ? double.infinity : due.km!.toDouble() * 30 / 500);
}

/// Everything to do for active vehicles, the most urgent first. Null until both lists are here.
final careProvider = Provider.autoDispose<List<CareItem>?>((ref) {
  final toDo = ref.watch(toDoProvider(null));
  if (toDo == null || !ref.watch(vehicleListProvider).hasValue) return null;
  final now = ref.watch(clockProvider)(), today = isoDay(now), staleAfter = ref.watch(staleAfterProvider);
  // The copy may be older than the archiving of a vehicle.
  final active = {for (final vehicle in ref.watch(vehiclesProvider)) vehicle.id: vehicle};
  return [
    for (final (:reminder, :provisional) in toDo)
      if (active[reminder.vehicleId] case final vehicle?)
        CareItem(
          reminder,
          vehicle,
          Due.of(
            reminder,
            today: now,
            distance: ref.watch(vehicleDistanceProvider(vehicle.id)),
            staleAfter: staleAfter,
          ),
          snoozed: reminder.snoozedUntil != null && today.compareTo(reminder.snoozedUntil!) < 0,
          provisional: provisional,
        ),
  ]..sort(CareItem.mostUrgentFirst);
});

/// What Care shows: the chosen vehicle's, or all of them.
final shownCareProvider = Provider.autoDispose<List<CareItem>?>((ref) {
  final chosen = ref.watch(chosenVehicleProvider);
  final items = ref.watch(careProvider);
  return chosen == null ? items : items?.where((item) => item.vehicle.id == chosen.id).toList();
});

/// Whether this account may change what the garage holds.
final managesCareProvider = Provider.autoDispose<bool>((ref) {
  final account = ref.watch(accountIdProvider);
  final role = account == null ? null : ref.watch(personalGarageProvider(account)).value?.role;
  return role == GarageRole.owner || role == GarageRole.member;
});

String careProblem(Object error, Strings s) => switch (error) {
  ApiFailure(code: 'stale_reminder') => s.careChanged,
  ApiFailure(code: ApiFailure.notFound) => s.careGone,
  ApiFailure(code: ApiFailure.permissionDenied || 'vehicle_archived') => s.careRefused,
  ApiFailure(code: 'invalid') => s.checkFields,
  _ => s.careUnconfirmed,
};
