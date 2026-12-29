import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';
import '../../../core/clock.dart';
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

  bool _justAnswered = false;

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    ref.watch(sessionInterceptorProvider).onSessionEnded = _sessionEnded;
    return const Restoring();
  }

  /// Ask the server who is signed in. The cookie itself is invisible to the app. Without an answer,
  /// open the copies of whoever was here last, if they may still be opened.
  Future<void> restore() async {
    state = const Restoring();
    final kept = OfflineAccess.read();
    final open = kept != null && ref.read(clockProvider)().isBefore(kept.until);
    final asking = _repository.session();
    try {
      _apply(open ? await asking.timeout(patience) : await asking);
      _justAnswered = true;
    } on TimeoutException {
      state = kept!.account;
      unawaited(asking.then(_confirm, onError: (_) {})); // The answer still counts when it comes.
    } on ApiFailure {
      state = open ? kept.account : RestoreFailed(locked: kept != null);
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

  /// Throws [ApiFailure] when the server cannot confirm, because the session is then still alive.
  Future<void> signOut({bool includeProvider = false}) async {
    final result = await _repository.signOut(includeProvider: includeProvider);
    if (state case SignedIn(:final user)) await _clear(user.id);
    if (result.logoutUrl case final url?) {
      // The session here is over. The browser comes back to a fresh sign-in page.
      visitPage(url);
    } else {
      state = SignedOut(SignInOptions(result.authMode, provider: result.oidcProviderName), chosen: true);
    }
  }

  /// Check a session that may have ended or changed while the app was in the background.
  /// It also lets this device open its copies for longer. Throws [ApiFailure] without an answer, and
  /// then changes nothing.
  Future<void> check() async {
    // The first check follows the answer that opened the app, which is still good.
    final answered = _justAnswered;
    _justAnswered = false;
    if (state is SignedIn && !answered) _confirm(await _repository.session());
  }

  void _confirm(Session session) {
    if (state is! SignedIn) return;
    session.user == null ? _sessionEnded() : _apply(session);
  }

  /// Leave nothing here that the server has too. The store stays closed, so an answer still on its
  /// way cannot bring anything back.
  Future<void> _clear(String accountId) async {
    OfflineAccess.forget();
    // Signing out closes the store, which must not happen halfway through.
    final held = ref.listen(localStoreProvider(accountId), (_, _) {});
    final store = held.read();
    await store.clearCopies();
    await store.close();
    held.close();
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
      OfflineAccess.keep(next, ref.read(clockProvider)().add(Duration(seconds: session.offlineAccessSeconds)));
    } else {
      OfflineAccess.forget();
    }
    state = next;
  }

  void _sessionEnded() {
    if (state case SignedIn(:final options, :final user, :final keepsCopies)) {
      // On a personal device the same person signs in again. On a shared one it may be anybody.
      if (!keepsCopies) unawaited(_clear(user.id));
      OfflineAccess.forget();
      state = SignedOut(options, sessionEnded: true);
    }
  }
}
