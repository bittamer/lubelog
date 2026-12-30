import '../../../core/api/generated/odometrix_api.dart';

sealed class AuthState {
  const AuthState();
}

/// The server has not said yet who is signed in.
class Restoring extends AuthState {
  const Restoring();
}

class RestoreFailed extends AuthState {
  const RestoreFailed({this.locked = false});

  /// This device has copies, but went without the server for longer than it may.
  final bool locked;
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
  const SignedOut(this.options, {this.sessionEnded = false, this.chosen = false, this.cleanupFailed = false});
  final SignInOptions options;

  /// The session ended by itself, so the screen should explain why it appeared.
  final bool sessionEnded;

  /// The person just signed out, so the next sign-in starts at Home and not on the page they left.
  final bool chosen, cleanupFailed;
}

class SignedIn extends AuthState {
  const SignedIn(
    this.user,
    this.options, {
    this.throughProvider = false,
    this.canUsePassword = false,
    this.canUseProvider = false,
    this.keepsCopies = false,
    this.confirmed = true,
  });
  final User user;
  final SignInOptions options;

  /// The identity provider may still have a session of its own.
  final bool throughProvider;

  /// How this account can prove again who it is. After a recovery link perhaps neither.
  final bool canUsePassword, canUseProvider;

  /// Whether the garage may stay on this device to be opened without the server. Never on a shared one.
  final bool keepsCopies;

  /// False while the app shows this device's copies and the server has yet to answer.
  final bool confirmed;
}
