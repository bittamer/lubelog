import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/app.dart';
import 'package:odometrix/app/appearance.dart';
import 'package:odometrix/core/api/transport.dart';
import 'package:odometrix/features/auth/presentation/auth_controller.dart';

const password = 'synthetic-Passphrase-42';

/// Behaves like the Django endpoints, including the CSRF token that changes at sign-in.
class FakeServer implements HttpClientAdapter {
  FakeServer({this.signedIn = false, this.mode = 'local'});

  bool signedIn, reachable = true;
  String mode;
  int _token = 0;
  Map<String, Object?> user = {
    'id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001',
    'username': 'sari',
    'display_name': 'Sari Wulandari',
    'email': '',
    'is_administrator': true,
  };
  Map<String, Object?> garage = {
    'id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
    'name': 'My garage',
    'currency': 'IDR',
    'currency_locked': false,
    'is_personal': true,
    'role': 'owner',
  };

  /// Only the garage call fails, as when the connection drops just after the session answer.
  bool garageReachable = true;
  final requests = <String>[];

  /// Holds the next answers back, to look at a screen while it waits.
  Completer<void>? gate;

  /// Another tab signed in, so this tab's token is stale.
  void replaceToken() => _token++;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add('${options.method} ${options.path}');
    final sent = body == null ? '' : utf8.decode([await for (final chunk in body) ...chunk]);
    await gate?.future;
    if (!reachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
    if (options.method == 'POST' && options.headers['X-CSRFToken'] != 'token-$_token') {
      return _error(403, 'csrf_failed');
    }
    switch (options.path) {
      case '/api/v1/auth/session/':
        return _session();
      case '/api/v1/auth/login/':
        if (mode == 'oidc') return _error(403, 'password_sign_in_disabled');
        final {'username': name, 'password': secret} = jsonDecode(sent) as Map<String, Object?>;
        if (name != user['username'] || secret != password) return _error(401, 'invalid_credentials');
        signedIn = true;
        _token++;
        return _session();
      case '/api/v1/auth/logout/':
        signedIn = false;
        return _session();
      case '/api/v1/me/':
        return signedIn ? _json(200, user) : _error(401, 'not_authenticated');
      case '/api/v1/garages/':
        if (!garageReachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
        if (!signedIn) return _error(401, 'not_authenticated');
        return _json(200, {
          'personal_garage': garage,
          'garages': [garage],
        });
    }
    return _error(404, 'not_found');
  }

  ResponseBody _session() =>
      _json(200, {'auth_mode': mode, 'csrf_token': 'token-$_token', 'user': signedIn ? user : null});

  ResponseBody _error(int status, String code) =>
      _json(status, {'code': code, 'detail': code, 'field_errors': <String, Object?>{}});

  ResponseBody _json(int status, Object? body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      'content-type': ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// Start the app the way bootstrap() does: ask for the session, then draw.
Future<ProviderContainer> launch(
  WidgetTester tester,
  FakeServer server, {
  Size size = const Size(412, 844),
  ThemeMode theme = ThemeMode.dark,
  double textScale = 1,
  bool reducedMotion = false,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: reducedMotion);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);

  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      dioProvider.overrideWithValue(Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = server),
    ],
  );
  addTearDown(container.dispose);
  container.read(appearanceProvider.notifier).choose(theme);
  await tester.runAsync(container.read(authControllerProvider.notifier).restore);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const OdometrixApp()));
  await settle(tester);
  return container;
}

/// Let real async work such as Dio finish, then the animations it caused.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Finder get usernameField => find.byType(TextField).first;
Finder get passwordField => find.byType(TextField).last;
Finder get signInButton => find.widgetWithText(TextButton, 'Sign in');

Future<void> enterCredentials(WidgetTester tester, {String name = 'sari', String secret = password}) async {
  await tester.enterText(usernameField, name);
  await tester.enterText(passwordField, secret);
  await tester.pump();
}
