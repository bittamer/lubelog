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

/// How this installation lets people in.
class SignInOptions {
  const SignInOptions(this.mode, {this.provider});
  final AuthMode mode;

  /// The identity provider's name, unless the installation has none.
  final String? provider;

  bool get allowsPassword => mode != AuthMode.oidc;
}

class SignedOut extends AuthState {
  const SignedOut(this.options, {this.sessionEnded = false, this.chosen = false});
  final SignInOptions options;

  /// The session ended by itself, so the screen should explain why it appeared.
  final bool sessionEnded;

  /// The person just signed out, so the next sign-in starts at Home and not on the page they left.
  final bool chosen;
}

class SignedIn extends AuthState {
  const SignedIn(
    this.user,
    this.options, {
    this.throughProvider = false,
    this.canUsePassword = false,
    this.canUseProvider = false,
  });
  final User user;
  final SignInOptions options;

  /// The identity provider may still have a session of its own.
  final bool throughProvider;

  /// How this account can prove again who it is. After a recovery link perhaps neither.
  final bool canUsePassword, canUseProvider;

  SignedIn withUser(User user) => SignedIn(
    user,
    options,
    throughProvider: throughProvider,
    canUsePassword: canUsePassword,
    canUseProvider: canUseProvider,
  );
}
