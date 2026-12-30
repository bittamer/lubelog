import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/clock.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/storage/protection.dart';
import '../../../core/sync/attachment_api.dart';
import '../../../core/sync/record_api.dart';
import '../../../core/sync/sync_engine.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../../care/domain/reminders.dart';
import '../../notifications/domain/notification_preferences.dart';
import '../../vehicles/domain/vehicles.dart';

/// Why the last pass stopped early.
enum SyncProblem {
  unreachable,
  storage,

  /// Another version of the app holds this device's storage or changed it last.
  version,
}

class SyncState {
  const SyncState({this.syncing = false, this.slow = false, this.problem});
  final bool syncing, slow;
  final SyncProblem? problem;
}

/// Syncs one account while its pages are open, and brings its session and garage up to date: on
/// request, when the browser says it is online again and, after a failure, at growing intervals.
final syncProvider = NotifierProvider.autoDispose.family<SyncController, SyncState, String>(SyncController.new);

class SyncController extends Notifier<SyncState> {
  SyncController(this._accountId);
  final String _accountId;

  static const pollInterval = Duration(minutes: 1);
  static const firstRetry = Duration(seconds: 5), longestRetry = Duration(minutes: 5);

  late SyncEngine _engine;
  late LocalStore _store;
  late AttachmentStore _attachments;
  Future<void>? _running;
  Timer? _retry, _progress;
  int _failures = 0;
  bool _asked = false, _pull = false, _refusedToo = false, _swept = false;

  @override
  SyncState build() {
    _store = ref.watch(localStoreProvider(_accountId));
    _attachments = ref.watch(attachmentStoreProvider(_accountId));
    _engine = SyncEngine(_store, ref.watch(recordApiProvider), _attachments, ref.watch(attachmentApiProvider));
    final stopListening = onOnline(() => unawaited(sync()));
    // A pass brings these up to date, whether or not a page shows them.
    ref
      ..listen(garageVehiclesProvider(_accountId), (_, _) {})
      ..listen(remindersProvider(_accountId), (_, _) {})
      ..listen(notificationPreferencesProvider(_accountId), (_, _) {})
      ..onDispose(() {
        stopListening();
        _retry?.cancel();
        _progress?.cancel();
      });
    // The app opened from this device's copies, so the server has already failed to answer once.
    final confirmed = switch (ref.read(authControllerProvider)) {
      SignedIn(:final confirmed) => confirmed,
      _ => true,
    };
    return SyncState(problem: confirmed ? null : SyncProblem.unreachable);
  }

  Future<void> undo(NewRecord entry, String id, Set<String> files) async {
    if (_left) throw const ApiFailure(ApiFailure.notAuthenticated);
    try {
      await _engine.undo(entry, id, files);
    } finally {
      if (!_left) unawaited(sync(pull: false));
    }
  }

  /// Always exchange changes. With [pull], refresh profiles even without a vehicle change.
  /// Queue requests during a pass so nothing saved meanwhile is left out.
  Future<void> sync({bool pull = true, bool refusedToo = false}) async {
    // Signed out meanwhile. What waits here goes out after the next sign-in.
    if (!ref.mounted) return;
    _asked = true;
    _pull |= pull;
    _refusedToo |= refusedToo;
    return _running ??= _run();
  }

  Future<void> _run() async {
    _retry?.cancel();
    state = SyncState(syncing: true, problem: state.problem);
    // Avoid flashing an indicator on every fast poll or save.
    _progress = Timer(const Duration(milliseconds: 750), () {
      state = SyncState(syncing: true, slow: true, problem: state.problem);
    });
    SyncProblem? problem;
    try {
      while (_asked && problem == null) {
        _asked = false;
        problem = await _pass();
        if (!ref.mounted) return;
      }
    } finally {
      // In one step with the last look at _asked, or a request in between would be forgotten.
      _progress?.cancel();
      _running = null;
    }
    _asked = false;
    state = SyncState(problem: problem);
    if (problem == null) {
      _failures = 0;
      _schedule(pollInterval);
      return;
    }
    final wait = firstRetry * (1 << _failures.clamp(0, 6));
    _failures++;
    _schedule(wait < longestRetry ? wait : longestRetry);
  }

  void _schedule(Duration delay) {
    // The shell requests an immediate pass on resume. A hidden page needs no wakeups.
    _retry = Timer(delay, () {
      if (WidgetsBinding.instance.lifecycleState
          case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.inactive) {
        return;
      }
      unawaited(sync(pull: false));
    });
  }

  /// Signed out, or somebody else signed in.
  bool get _left =>
      !ref.mounted || ref.read(accountIdProvider) != _accountId || ref.read(authControllerProvider.notifier).signingOut;

  /// Neither of these may hold up the next record.
  void _afterPull() {
    if (!ref.read(keepsCopiesProvider)) return;
    final vehicles = ref.read(garageVehiclesProvider(_accountId)).value ?? const [];
    unawaited(ref.read(thumbnailsProvider(_accountId)).loadAll(vehicles));
    unawaited(ref.read(storageProtectionProvider.notifier).request());
  }

  Future<SyncProblem?> _pass() async {
    final pull = _pull, refusedToo = _refusedToo;
    _pull = _refusedToo = false;
    try {
      if (_left) return null;
      await ref.read(authControllerProvider.notifier).check();
      if (_left) return null;
      Object? unsent;
      try {
        await _engine.push(refusedToo: refusedToo);
      } on ApiFailure {
        rethrow;
      } on Object catch (error) {
        // Without storage the garage can still be up to date on the screen.
        unsent = error;
      }
      if (!_left) {
        final garage = personalGarageProvider(_accountId);
        // A garage that failed to open stays failed until it is asked for again.
        final id =
            (ref.read(garage).hasError ? await ref.read(garage.notifier).refresh() : await ref.read(garage.future)).id;
        if (_left) return null;
        final vehicles = ref.read(garageVehiclesProvider(_accountId).notifier);
        final reminders = ref.read(remindersProvider(_accountId).notifier);
        if (pull || unsent != null) await vehicles.refresh();
        if (_left) return null;
        // Those that failed to open have no copy here, so a change elsewhere is not what they wait for.
        if (pull || unsent != null || ref.read(remindersProvider(_accountId)).hasError) await reminders.refresh();
        if (_left) return null;
        // Neither a record nor a reminder may wait for these.
        if (pull) {
          unawaited(ref.read(notificationPreferencesProvider(_accountId).notifier).refresh().catchError((_) {}));
        }
        await Future.wait([
          ref.read(garage.notifier).refresh(),
          if (unsent == null) _engine.pull(id, refreshVehicles: vehicles.refresh, refreshReminders: reminders.refresh),
        ]);
      }
      if (unsent != null) {
        _pull |= pull;
        return unsent is OtherAppVersion ? SyncProblem.version : SyncProblem.storage;
      }
      if (_left) return null;
      await _store.markSynced(ref.read(clockProvider)());
      if (!_left && !_swept) {
        _swept = true;
        await _attachments.sweep();
      }
      if (!_left) _afterPull();
      return null;
    } on ApiFailure {
      _pull |= pull;
      return SyncProblem.unreachable;
    } on Object catch (error) {
      // Whatever the server confirmed meanwhile is confirmed again by the next pass.
      _pull |= pull;
      return error is OtherAppVersion ? SyncProblem.version : SyncProblem.storage;
    }
  }
}
