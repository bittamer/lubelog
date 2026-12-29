import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  Future<void> signIn(String username, String password) async => _apply(await _repository.signIn(username, password));

  /// Throws [ApiFailure] when the server cannot confirm, because the session is then still alive.
  Future<void> signOut() async => _apply(await _repository.signOut());

  /// Check a session that may have ended or changed while the app was in the background.
  Future<void> refresh() async {
    if (state is! SignedIn) return;
    try {
      final user = await _repository.me();
      if (state case SignedIn(:final mode)) state = SignedIn(user, mode);
    } on ApiFailure {
      // An ended session arrives through _sessionEnded. Being offline changes nothing here.
    }
  }

  void _apply(Session session) {
    state = switch (session.user) {
      final user? => SignedIn(user, session.authMode),
      null => SignedOut(session.authMode),
    };
  }

  void _sessionEnded() {
    if (state case SignedIn(:final mode)) state = SignedOut(mode, sessionEnded: true);
  }
}
