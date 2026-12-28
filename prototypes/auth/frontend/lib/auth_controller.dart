import 'package:flutter/foundation.dart';

import 'auth_api.dart';
import 'browser.dart';

enum AuthStage { loading, unreachable, signedOut, signedIn, leaving }

/// Unsaved text and the account it belongs to. It survives session expiry on this device.
class Draft {
  const Draft(this.ownerId, this.text);

  final String ownerId;
  final String text;
}

class AuthController extends ChangeNotifier {
  AuthController(this._api, this._browser) {
    _browser.onReturn(refresh);
  }

  static const _prefix = 'odx.draft.';
  static const _lastAccountKey = 'odx.last_account';

  final AuthApi _api;
  final Browser _browser;

  AuthStage stage = AuthStage.loading;
  Account? account;
  String garageName = '';

  /// A stable code. The UI turns it into words.
  String? notice;
  String? recoveryToken;

  Iterable<String> get _draftKeys =>
      _browser.keys.where((key) => key.startsWith(_prefix));
  bool get hasDraft => _draftKeys.isNotEmpty;
  bool get hasForeignDraft =>
      _draftKeys.any((key) => key != '$_prefix${account?.id}');

  Draft? get ownDraft {
    final id = account?.id;
    if (id == null) return null;
    final text = _browser.read('$_prefix$id');
    return text == null ? null : Draft(id, text);
  }

  Future<void> start() async {
    final address = _browser.location;
    if (address.path == '/recover' && address.fragment.isNotEmpty) {
      recoveryToken = address.fragment;
      _browser.replaceAddress('/recover');
    }
    final query = Map.of(address.queryParameters);
    final failure = query.remove('auth_error');
    if (failure != null) {
      _browser.replaceAddress(
        Uri(
          path: address.path,
          queryParameters: query.isEmpty ? null : query,
        ).toString(),
      );
    }
    if (address.path == '/signed-out') notice = 'signed_out';
    if (failure != null) notice = failure;
    await refresh();
  }

  /// Asks the server who is signed in. The server is the only authority on that.
  Future<void> refresh() async {
    try {
      final current = await _api.session();
      if (current == null) {
        _endLocally();
      } else {
        final garage = current.sessionKind == 'recovery'
            ? const <String, dynamic>{}
            : await _api.get('/api/v1/garage', current.id);
        account = current;
        garageName = garage['name'] as String? ?? '';
        _browser.write(_lastAccountKey, current.id);
        if (notice == 'session_ended' || notice == 'signed_out') notice = null;
        stage = AuthStage.signedIn;
      }
    } on ServerUnreachable {
      stage = AuthStage.unreachable;
    } on ApiException catch (error) {
      if (error.status == 401) {
        _endLocally();
      } else {
        stage = AuthStage.unreachable;
      }
    }
    notifyListeners();
  }

  /// The server cannot tell an expired session from no session. A remembered account can.
  void _endLocally() {
    if (_browser.read(_lastAccountKey) != null) {
      _browser.remove(_lastAccountKey);
      notice ??= 'session_ended';
    }
    account = null;
    garageName = '';
    stage = AuthStage.signedOut;
  }

  Future<void> signIn({
    bool sharedDevice = false,
    bool reauthenticate = false,
  }) async {
    final address = _browser.location;
    final returnPath = const {'/recover', '/signed-out'}.contains(address.path)
        ? '/'
        : Uri(
            path: address.path,
            query: address.hasQuery ? address.query : null,
          ).toString();
    await _guard(() async {
      final owner = account?.id;
      final data = await _api.send(owner, 'POST', '/api/v1/auth/login', {
        'next': returnPath,
        'shared_device': sharedDevice,
        'reauthenticate': reauthenticate,
      });
      stage = AuthStage.leaving;
      _browser.navigate(data['authorization_url'] as String);
    });
  }

  void editDraft(String text) {
    if (account == null) return;
    if (text == garageName) {
      discardDraft();
    } else {
      _browser.write('$_prefix${account!.id}', text);
    }
  }

  void discardDraft() => _browser.remove('$_prefix${account!.id}');

  Future<void> saveGarage(String name) => _guard(() async {
    final owner = account?.id;
    final data = await _api.send(owner, 'PATCH', '/api/v1/garage', {
      'name': name,
    });
    if (account?.id != owner) return;
    garageName = data['name'] as String;
    if (ownDraft != null) discardDraft();
    notice = 'saved';
  });

  Future<void> revokeOthers() => _guard(() async {
    await _api.send(account?.id, 'POST', '/api/v1/auth/sessions/revoke-others');
    notice = 'others_revoked';
  });

  Future<void> signOut({required bool alsoProvider}) => _guard(() async {
    final owner = account?.id;
    final data = await _api.send(owner, 'POST', '/api/v1/auth/logout', {
      'provider': alsoProvider,
    });
    if (account?.id != owner) return;
    _browser.remove(_lastAccountKey);
    if (ownDraft != null) discardDraft();
    account = null;
    garageName = '';
    final redirect = data['redirect'] as String?;
    if (redirect != null) {
      stage = AuthStage.leaving;
      _browser.navigate(redirect);
      return;
    }
    notice = data['provider_unavailable'] == true
        ? 'signed_out_provider_unavailable'
        : 'signed_out';
    stage = AuthStage.signedOut;
  });

  Future<void> redeemRecovery() => _guard(() async {
    final token = recoveryToken;
    recoveryToken = null;
    await _api.send(account?.id, 'POST', '/api/v1/auth/recover', {
      'token': token,
    });
    _browser.replaceAddress('/');
    await refresh();
  });

  Future<void> _guard(Future<void> Function() action) async {
    notice = null;
    try {
      await action();
    } on ServerUnreachable {
      notice = 'server_unreachable';
    } on ApiException catch (error) {
      if (error.status == 401) {
        _endLocally();
      } else {
        notice = error.code;
      }
    }
    notifyListeners();
  }
}
