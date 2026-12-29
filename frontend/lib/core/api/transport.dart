import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform/page.dart';
import 'api_failure.dart';
import 'generated/odometrix_api.dart';

final dioProvider = Provider<Dio>(
  (ref) => Dio(
    BaseOptions(
      baseUrl: pageOrigin,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  ),
);

final sessionInterceptorProvider = Provider<SessionInterceptor>((ref) {
  final dio = ref.watch(dioProvider);
  final interceptor = SessionInterceptor(dio);
  dio.interceptors.add(interceptor);
  ref.onDispose(() => dio.interceptors.remove(interceptor));
  return interceptor;
});

final apiProvider = Provider<OdometrixApi>((ref) {
  ref.watch(sessionInterceptorProvider);
  return OdometrixApi(ref.watch(dioProvider));
});

/// Follows the server's session. The browser keeps the session cookie out of reach of this code,
/// so all that passes through here is the CSRF token.
class SessionInterceptor extends Interceptor {
  SessionInterceptor(this._dio);

  final Dio _dio;
  String _csrfToken = '';

  /// Called when the server no longer recognizes the session.
  void Function()? onSessionEnded;

  static const _retried = 'odx.csrfRetried';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.method != 'GET') options.headers['X-CSRFToken'] = _csrfToken;
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    if (response.data case {'csrf_token': final String token}) _csrfToken = token;
    handler.next(response);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    switch (ApiFailure.from(err).code) {
      case ApiFailure.csrfFailed when options.extra[_retried] != true:
        // Signing in from another tab replaces the token. The server refused before acting, so
        // sending the request again is safe.
        try {
          await OdometrixApi(_dio).auth.getSession();
          // A sent form cannot be sent twice.
          if (options.data case final FormData form) options.data = form.clone();
          return handler.resolve(await _dio.fetch<dynamic>(options..extra[_retried] = true));
        } on DioException catch (error) {
          return handler.next(error);
        }
      case ApiFailure.notAuthenticated:
        onSessionEnded?.call();
    }
    handler.next(err);
  }
}
