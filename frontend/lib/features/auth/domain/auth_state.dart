import '../../../core/api/generated/odometrix_api.dart';

sealed class AuthState {
  const AuthState();
}

/// The server has not said yet who is signed in.
class Restoring extends AuthState {
  const Restoring();
}

class RestoreFailed extends AuthState {
  const RestoreFailed();
}

class SignedOut extends AuthState {
  const SignedOut(this.mode, {this.sessionEnded = false});
  final AuthMode mode;

  /// The session ended by itself, so the screen should explain why it appeared.
  final bool sessionEnded;

  bool get allowsPassword => mode != AuthMode.oidc;
}

class SignedIn extends AuthState {
  const SignedIn(this.user, this.mode);
  final User user;
  final AuthMode mode;
}
