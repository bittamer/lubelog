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
  Future<Session> signIn(String username, String password) => ApiFailure.guard(
    () => _api.auth.login(
      body: LoginRequest(username: username, password: password),
    ),
  );

  /// The provider's address for the browser to open. Fails if the provider does not answer.
  Future<String> startProviderSignIn(String returnTo) async =>
      (await ApiFailure.guard(() => _api.auth.startOidcLogin(body: OidcLoginRequest(returnTo: returnTo))))
          .authorizationUrl;

  Future<SignedOutSession> signOut({required bool includeProvider}) =>
      ApiFailure.guard(() => _api.auth.logout(body: LogoutRequest(includeProvider: includeProvider)));
  Future<User> me() => ApiFailure.guard(_api.accounts.getMe);
}
