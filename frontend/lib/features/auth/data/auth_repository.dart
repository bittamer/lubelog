import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';

final authRepositoryProvider = Provider((ref) => AuthRepository(ref.watch(apiProvider)));

/// Session calls. Every failure is an [ApiFailure].
class AuthRepository {
  const AuthRepository(this._api);
  final OdometrixApi _api;

  Future<Session> session() => ApiFailure.guard(_api.auth.getSession);
  Future<Session> signIn(String username, String password, {required bool sharedDevice}) => ApiFailure.guard(
    () => _api.auth.login(
      body: LoginRequest(username: username, password: password, sharedDevice: sharedDevice),
    ),
  );

  /// Uses the link up.
  Future<Session> recover(String token) =>
      ApiFailure.guard(() => _api.auth.useRecoveryLink(body: RecoveryRequest(token: token)));

  /// The provider's address for the browser to open. Fails if the provider does not answer.
  Future<String> startProviderSignIn(String returnTo, {required bool sharedDevice}) async => (await ApiFailure.guard(
    () => _api.auth.startOidcLogin(
      body: OidcLoginRequest(returnTo: returnTo, sharedDevice: sharedDevice),
    ),
  )).authorizationUrl;

  /// The same for proving again who is signed in.
  Future<String> startProviderConfirmation(String returnTo) async => (await ApiFailure.guard(
    () => _api.auth.startOidcReauthentication(body: OidcReauthenticateRequest(returnTo: returnTo)),
  )).authorizationUrl;

  Future<void> confirm(String password) =>
      ApiFailure.guard(() => _api.auth.reauthenticate(body: ReauthenticateRequest(password: password)));

  /// Every signed-in device, the latest one first.
  Future<List<ActiveSession>> sessions() async => (await ApiFailure.guard(_api.accounts.listSessions)).sessions;
  Future<void> endSession(String id) => ApiFailure.guard(() => _api.accounts.revokeSession(sessionId: id));
  Future<void> endOtherSessions() => ApiFailure.guard(_api.accounts.revokeOtherSessions);

  /// The answer carries a new CSRF token, which the transport keeps.
  Future<void> changePassword(String password, {required bool endOthers}) => ApiFailure.guard(
    () => _api.accounts.changePassword(
      body: PasswordChangeRequest(newPassword: password, revokeOthers: endOthers),
    ),
  );

  Future<SignedOutSession> signOut({required bool includeProvider}) =>
      ApiFailure.guard(() => _api.auth.logout(body: LogoutRequest(includeProvider: includeProvider)));
  Future<User> me() => ApiFailure.guard(_api.accounts.getMe);
}
