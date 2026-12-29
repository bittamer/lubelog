import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';
import '../data/auth_repository.dart';
import '../domain/auth_state.dart';

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    ref.watch(sessionInterceptorProvider).onSessionEnded = _sessionEnded;
    return const Restoring();
  }

  /// Ask the server who is signed in. The cookie itself is invisible to the app.
  Future<void> restore() async {
    state = const Restoring();
    try {
      _apply(await _repository.session());
    } on ApiFailure {
      state = const RestoreFailed();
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
    if (result.logoutUrl case final url?) {
      // The session here is over. The browser comes back to a fresh sign-in page.
      visitPage(url);
    } else {
      state = SignedOut(SignInOptions(result.authMode, provider: result.oidcProviderName), chosen: true);
    }
  }

  /// Check a session that may have ended or changed while the app was in the background.
  Future<void> refresh() async {
    if (state is! SignedIn) return;
    try {
      final user = await _repository.me();
      if (state case final SignedIn current) state = current.withUser(user);
    } on ApiFailure {
      // An ended session arrives through _sessionEnded. Being offline changes nothing here.
    }
  }

  void _apply(Session session) {
    final options = SignInOptions(session.authMode, provider: session.oidcProviderName);
    state = switch (session.user) {
      final user? => SignedIn(
        user,
        options,
        throughProvider: session.sessionMethod == SessionMethod.oidc,
        canUsePassword: session.canUsePassword,
        canUseProvider: session.canUseProvider,
      ),
      null => SignedOut(options),
    };
  }

  void _sessionEnded() {
    if (state case SignedIn(:final options)) state = SignedOut(options, sessionEnded: true);
  }
}
