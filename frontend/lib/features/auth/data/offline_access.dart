import 'dart:convert';

import '../../../app/platform/page.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../domain/auth_state.dart';

/// Who used this browser last and until when, so that the app can open that account's copies without
/// the server. It holds nothing that opens the account anywhere: no password, cookie or token.
class OfflineAccess {
  const OfflineAccess._(this.account, this.until);
  final SignedIn account;
  final DateTime until;

  static const _name = 'account';

  static void keep(SignedIn account, DateTime until) {
    final SignedIn(:user, :options) = account;
    savePreference(
      _name,
      jsonEncode({
        'until': until.toUtc().toIso8601String(),
        // Offline nothing needs the address.
        'user': {...user.toJson(), 'email': ''},
        'mode': options.mode.toJson(),
        'provider': options.provider,
        'through_provider': account.throughProvider,
        'can_use_password': account.canUsePassword,
        'can_use_provider': account.canUseProvider,
      }),
    );
  }

  static void forget() => forgetPreference(_name);

  /// Null when nobody may open copies here, or when another version of the app wrote it differently.
  static OfflineAccess? read() {
    final kept = readPreference(_name);
    if (kept == null) return null;
    try {
      final body = jsonDecode(kept) as Map<String, Object?>;
      return OfflineAccess._(
        SignedIn(
          User.fromJson(body['user']! as Map<String, Object?>),
          SignInOptions(AuthMode.fromJson(body['mode']), provider: body['provider'] as String?),
          throughProvider: body['through_provider']! as bool,
          canUsePassword: body['can_use_password']! as bool,
          canUseProvider: body['can_use_provider']! as bool,
          keepsCopies: true,
          confirmed: false,
        ),
        DateTime.parse(body['until']! as String),
      );
    } on Object {
      return null;
    }
  }
}
