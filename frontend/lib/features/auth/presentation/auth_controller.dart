import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../app/preferences.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';
import '../../../core/clock.dart';
import '../../../core/storage/attachment_store.dart';
import '../../../core/storage/local_store.dart';
import '../data/auth_repository.dart';
import '../data/offline_access.dart';
import '../domain/auth_state.dart';

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Whether the signed-in account's garage may stay on this device.
final keepsCopiesProvider = Provider<bool>(
  (ref) => ref.watch(authControllerProvider.select((auth) => auth is SignedIn && auth.keepsCopies)),
);

class AuthController extends Notifier<AuthState> {
  /// How long an answer may take before the app opens this device's copies. A server that is gone
  /// often leaves requests hanging instead of refusing them. web/sw.js waits as long for the page.
  static const patience = Duration(milliseconds: 2500);

  bool _justAnswered = false, _leaving = false;
  Timer? _expiry;
  DateTime? _until;

  void _arm(DateTime? until) {
    _expiry?.cancel();
    _until = until;
    if (until == null) return;
    final left = until.difference(ref.read(clockProvider)());
    // Browser timers cannot represent the full default 30 days in milliseconds.
    const day = Duration(days: 1);
    _expiry = Timer(left > day ? day : left, () {
      if (!_lockIfExpired()) _arm(until);
    });
  }

  bool _lockIfExpired() {
    final until = _until;
    if (until == null || ref.read(clockProvider)().isBefore(until)) return false;
    _arm(null);
    state = const RestoreFailed(locked: true);
    return true;
  }

  void _open(OfflineAccess kept) {
    state = kept.account;
    _arm(kept.until);
    _lockIfExpired();
  }

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    ref.watch(sessionInterceptorProvider).onSessionEnded = _sessionEnded;
    ref.onDispose(() => _expiry?.cancel());
    return const Restoring();
  }

  /// Ask the server who is signed in. The cookie itself is invisible to the app. Without an answer,
  /// open the copies of whoever was here last, if they may still be opened.
  Future<void> restore() async {
    _arm(null);
    state = const Restoring();
    final kept = OfflineAccess.read();
    final open = kept != null && ref.read(clockProvider)().isBefore(kept.until);
    final asking = _repository.session();
    try {
      _apply(open ? await asking.timeout(patience) : await asking);
      _justAnswered = true;
    } on TimeoutException {
      _open(kept!);
      unawaited(
        asking.then((answer) {
          if (ref.mounted && identical(state, kept.account)) _confirm(answer);
        }, onError: (_) {}),
      );
    } on ApiFailure {
      if (open) {
        _open(kept);
      } else {
        state = RestoreFailed(locked: kept != null);
      }
    }
  }

  /// Throws [ApiFailure] and leaves the state alone when the server refuses.
  Future<void> signIn(String username, String password, {bool sharedDevice = false}) async =>
      _apply(await _repository.signIn(username, password, sharedDevice: sharedDevice));

  /// Sign in with an operator's link, which works once. Throws [ApiFailure] when it is spent.
  Future<void> recover(String token) async => _apply(await _repository.recover(token));

  /// Prove again who is signed in. Throws [ApiFailure] when the password is wrong.
  Future<void> confirm(String password) => _repository.confirm(password);

  /// The same at the identity provider, which returns the browser to [returnTo] with the outcome.
  Future<void> openProviderToConfirm(String returnTo) async =>
      visitPage(await _repository.startProviderConfirmation(returnTo));

  /// Leave for the identity provider, which returns the browser to [returnTo]. Throws [ApiFailure]
  /// and stays here when the provider does not answer.
  Future<void> openProvider(String returnTo, {bool sharedDevice = false}) async =>
      visitPage(await _repository.startProviderSignIn(returnTo, sharedDevice: sharedDevice));

  /// Return work to review before contacting the server. Only a fresh, explicitly
  /// confirmed snapshot authorizes deletion. A failed logout never spends that consent.
  Future<PendingWork?> signOut({bool includeProvider = false, PendingWork? discard}) async {
    final auth = state;
    if (auth is! SignedIn || _leaving) return null;
    final account = auth.user.id;
    final store = ref.read(localStoreProvider(account));
    PendingWork? work;
    try {
      work = await store.pendingWork();
    } on Object {
      // Broken or unavailable storage must never trap someone in a server session.
      // Keep all pending work and warn even if clearing the replaceable data succeeds.
    }
    if (_leaving || !_current(account)) return null;
    if (work != null && !work.isEmpty && (discard == null || !discard.matches(work))) return work;
    _leaving = true;
    try {
      final result = await _repository.signOut(includeProvider: includeProvider);
      if (!_current(account)) return null;
      final cleared = await _clear(account, discard: work);
      state = SignedOut(
        SignInOptions(result.authMode, provider: result.oidcProviderName),
        chosen: true,
        cleanupFailed: work == null || !cleared,
      );
      if (result.logoutUrl case final url?) visitPage(url);
      return null;
    } finally {
      _leaving = false;
    }
  }

  bool _current(String account) => ref.mounted && state is SignedIn && (state as SignedIn).user.id == account;

  bool get signingOut => _leaving;

  /// Check a session that may have ended or changed while the app was in the background.
  /// Without an answer only a personal device within its offline window stays open.
  Future<void> check() async {
    // The first check follows the answer that opened the app, which is still good.
    final answered = _justAnswered;
    _justAnswered = false;
    if (_lockIfExpired() || state is! SignedIn || answered) return;
    final before = state;
    try {
      final answer = await _repository.session();
      if (ref.mounted && identical(before, state)) _confirm(answer);
    } on ApiFailure {
      if (ref.mounted && identical(before, state) && before is SignedIn && !before.keepsCopies) {
        unawaited(_clear(before.user.id));
        state = const RestoreFailed();
      }
      rethrow;
    }
  }

  void _confirm(Session session) {
    if (!ref.mounted || _leaving || state is! SignedIn) return;
    session.user == null ? _sessionEnded() : _apply(session);
  }

  /// Leave nothing here that the server has too. The store stays closed, so an answer still on its
  /// way cannot bring anything back.
  Future<bool> _clear(String accountId, {PendingWork? discard}) async {
    _arm(null);
    OfflineAccess.forget();
    for (final key in [
      'vehicle',
      'language',
      'theme',
      'distance',
      'volume',
      'stale_after',
      'stats_period',
      'dashboard_metrics',
      'notifications',
    ]) {
      forgetPreference(own(accountId, key));
    }
    final held = ref.listen(attachmentStoreProvider(accountId), (_, _) {});
    final store = ref.read(localStoreProvider(accountId));
    try {
      return await held.read().clearCopies(discard: discard);
    } on Object {
      return false;
    } finally {
      await store.close();
      held.close();
    }
  }

  void _apply(Session session) {
    final options = SignInOptions(session.authMode, provider: session.oidcProviderName);
    final next = switch (session.user) {
      final user? => SignedIn(
        user,
        options,
        throughProvider: session.sessionMethod == SessionMethod.oidc,
        canUsePassword: session.canUsePassword,
        canUseProvider: session.canUseProvider,
        keepsCopies: session.offlineAccessSeconds > 0,
      ),
      null => SignedOut(options),
    };
    if (next case SignedIn(keepsCopies: true)) {
      final until = ref.read(clockProvider)().add(Duration(seconds: session.offlineAccessSeconds));
      OfflineAccess.keep(next, until);
      _arm(until);
    } else {
      _arm(null);
      OfflineAccess.forget();
    }
    state = next;
  }

  void _sessionEnded() {
    if (state case SignedIn(:final options, :final user, :final keepsCopies)) {
      // On a personal device the same person signs in again. On a shared one it may be anybody.
      _arm(null);
      if (!keepsCopies) unawaited(_clear(user.id));
      OfflineAccess.forget();
      state = SignedOut(options, sessionEnded: true);
    }
  }
}
