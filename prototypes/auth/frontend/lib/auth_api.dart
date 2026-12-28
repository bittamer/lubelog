import 'dart:convert';

import 'package:http/http.dart' as http;

/// A refusal from the server, identified by a stable code.
class ApiException implements Exception {
  const ApiException(this.status, this.code);

  final int status;
  final String code;

  @override
  String toString() => 'ApiException($status, $code)';
}

/// The Odometrix server could not be reached at all.
class ServerUnreachable implements Exception {
  const ServerUnreachable();
}

class Account {
  const Account({
    required this.id,
    required this.displayName,
    required this.email,
    required this.sessionKind,
    required this.expiresAt,
    required this.recentlyAuthenticated,
  });

  final String id;
  final String displayName;
  final String email;
  final String sessionKind;
  final DateTime expiresAt;
  final bool recentlyAuthenticated;
}

/// Same-origin API client. The browser attaches the HttpOnly session cookie, and this class only
/// ever holds the CSRF token. It never sees an OIDC token.
class AuthApi {
  AuthApi(this._client, this._origin);

  final http.Client _client;
  final Uri _origin;
  String _csrfToken = '';

  Future<Account?> session() async {
    final data = await _once('GET', '/api/v1/auth/session', null);
    _csrfToken = data['csrf_token'] as String;
    final account = data['account'] as Map<String, dynamic>?;
    if (account == null) return null;
    final session = data['session'] as Map<String, dynamic>;
    return Account(
      id: account['id'] as String,
      displayName: account['display_name'] as String,
      email: account['email'] as String,
      sessionKind: session['kind'] as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        (session['expires_at'] as int) * 1000,
      ),
      recentlyAuthenticated: session['recently_authenticated'] as bool,
    );
  }

  Future<Map<String, dynamic>> get(String path, String owner) =>
      _once('GET', path, null, owner);

  /// Sends a change. A sign-in in another tab rotates the CSRF token, so a CSRF refusal refreshes
  /// it and retries once. The server refuses before acting, which makes the retry safe.
  Future<Map<String, dynamic>> send(
    String? owner,
    String method,
    String path, [
    Map<String, Object?> body = const {},
  ]) async {
    try {
      return await _once(method, path, body, owner);
    } on ApiException catch (error) {
      if (error.code != 'csrf_failed') rethrow;
      final current = await session();
      if (current?.id != owner) {
        throw const ApiException(401, 'different_account');
      }
      return _once(method, path, body, owner);
    }
  }

  Future<Map<String, dynamic>> _once(
    String method,
    String path,
    Map<String, Object?>? body, [
    String? owner,
  ]) async {
    final request = http.Request(method, _origin.resolve(path));
    if (owner != null) request.headers['X-Expected-Account'] = owner;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.headers['X-CSRFToken'] = _csrfToken;
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on http.ClientException {
      throw const ServerUnreachable();
    }
    Object? data;
    try {
      data = jsonDecode(response.body);
    } on FormatException {
      data = null;
    }
    final map = data is Map<String, dynamic> ? data : <String, dynamic>{};
    if (response.statusCode >= 400) {
      throw ApiException(
        response.statusCode,
        map['code'] as String? ?? 'server_error',
      );
    }
    return map;
  }
}
