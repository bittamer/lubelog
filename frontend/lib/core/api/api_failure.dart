import 'package:dio/dio.dart';

import 'generated/odometrix_api.dart';

/// Why a request did not succeed, in terms a screen can act on.
class ApiFailure implements Exception {
  const ApiFailure(this.code, {this.fields = const {}});

  factory ApiFailure.from(Object error) {
    if (error is ApiFailure) return error;
    final body = error is DioException ? error.response?.data : null;
    if (body is Map<String, Object?>) {
      try {
        final answer = ApiError.fromJson(body);
        return ApiFailure(answer.code, fields: answer.fieldErrors.keys.toSet());
      } on Object {
        // Something between the app and Django answered, such as a proxy's own error page.
      }
    }
    // A download that fails still has its answer in a stream, unread. The type tells Django's own
    // errors from a proxy's page.
    if (body is ResponseBody && '${body.headers['content-type']}'.contains('application/json')) {
      if (body.statusCode == 401) return const ApiFailure(notAuthenticated);
      if (body.statusCode == 404) return const ApiFailure(notFound);
      if (body.statusCode == 400) return const ApiFailure(invalid);
      if (body.statusCode == 500) return const ApiFailure(serverError);
    }
    return const ApiFailure(unreachable);
  }

  /// Run an API call and turn any error into an [ApiFailure].
  static Future<T> guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on Object catch (error) {
      throw ApiFailure.from(error);
    }
  }

  /// No usable answer: offline, timed out, or not from Odometrix.
  static const unreachable = 'unreachable';
  static const invalidCredentials = 'invalid_credentials';
  static const notAuthenticated = 'not_authenticated';
  static const csrfFailed = 'csrf_failed';
  static const passwordSignInDisabled = 'password_sign_in_disabled';
  static const providerUnavailable = 'provider_unavailable';

  /// The person has to prove again who they are. Nothing was changed.
  static const reauthenticationRequired = 'reauthentication_required';
  static const recoveryLinkInvalid = 'recovery_link_invalid';
  static const notFound = 'not_found';

  /// The server does not understand the request, perhaps because it runs another version.
  static const invalid = 'invalid';

  /// The server itself failed, and may do better next time.
  static const serverError = 'server_error';
  static const permissionDenied = 'permission_denied';

  /// Somebody removed this file. It must not come back.
  static const attachmentRemoved = 'attachment_removed';
  static const fileTooLarge = 'file_too_large';

  static const photoTooLarge = 'photo_too_large';
  static const invalidPhoto = 'invalid_photo';
  static const currencyLocked = 'currency_locked';

  final String code;

  /// The names of the fields the server refused.
  final Set<String> fields;

  @override
  String toString() => 'ApiFailure($code)';
}
