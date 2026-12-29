import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/clock.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/attachment_api.dart';
import '../../../core/sync/record_api.dart';
import '../../../core/sync/sync_engine.dart';
import '../../garage/data/garage_repository.dart';

/// Why the last pass stopped early.
enum SyncProblem { unreachable, storage }

class SyncState {
  const SyncState({this.syncing = false, this.problem});
  final bool syncing;
  final SyncProblem? problem;
}

/// Syncs one account while its pages are open: on request, when the browser says it is online again
/// and, after a failure, at growing intervals.
final syncProvider = NotifierProvider.autoDispose.family<SyncController, SyncState, String>(SyncController.new);

class SyncController extends Notifier<SyncState> {
  SyncController(this._accountId);
  final String _accountId;

  static const firstRetry = Duration(seconds: 5), longestRetry = Duration(minutes: 5);

  late SyncEngine _engine;
  late LocalStore _store;
  late AttachmentStore _attachments;
  Future<void>? _running;
  Timer? _retry;
  int _failures = 0;
  bool _asked = false, _pull = false, _refusedToo = false, _swept = false;

  @override
  SyncState build() {
    _store = ref.watch(localStoreProvider(_accountId));
    _attachments = ref.watch(attachmentStoreProvider(_accountId));
    _engine = SyncEngine(_store, ref.watch(recordApiProvider), _attachments, ref.watch(attachmentApiProvider));
    final stopListening = onOnline(() => unawaited(sync()));
    ref.onDispose(() {
      stopListening();
      _retry?.cancel();
    });
    return const SyncState();
  }

  /// Send what waits, then fetch what is new unless [pull] is false. A request during a pass adds
  /// another one behind it, so nothing saved meanwhile is left out.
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
    SyncProblem? problem;
    try {
      while (_asked && problem == null) {
        _asked = false;
        problem = await _pass();
        if (!ref.mounted) return;
      }
    } finally {
      // In one step with the last look at _asked, or a request in between would be forgotten.
      _running = null;
    }
    _asked = false;
    state = SyncState(problem: problem);
    if (problem == null) {
      _failures = 0;
      return;
    }
    final wait = firstRetry * (1 << _failures.clamp(0, 6));
    _failures++;
    _retry = Timer(wait < longestRetry ? wait : longestRetry, () => unawaited(sync(pull: false)));
  }

  Future<SyncProblem?> _pass() async {
    final pull = _pull, refusedToo = _refusedToo;
    _pull = _refusedToo = false;
    try {
      await _engine.push(refusedToo: refusedToo);
      if (pull && ref.mounted) {
        await _engine.pull((await ref.read(personalGarageProvider(_accountId).future)).id);
      }
      if (ref.mounted) await _store.markSynced(ref.read(clockProvider)());
      if (ref.mounted && !_swept) {
        _swept = true;
        await _attachments.sweep();
      }
      return null;
    } on ApiFailure {
      _pull |= pull;
      return SyncProblem.unreachable;
    } on Object {
      // Whatever the server confirmed meanwhile is confirmed again by the next pass.
      _pull |= pull;
      return SyncProblem.storage;
    }
  }
}
