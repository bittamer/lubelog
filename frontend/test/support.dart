import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/app.dart';
import 'package:odometrix/app/appearance.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/sheet.dart';
import 'package:odometrix/core/api/transport.dart';
import 'package:odometrix/features/auth/presentation/auth_controller.dart';
import 'package:odometrix/features/garage/domain/vehicle_choice.dart';

const password = 'synthetic-Passphrase-42';

/// Behaves like the Django endpoints, including the CSRF token that changes at sign-in.
class FakeServer implements HttpClientAdapter {
  FakeServer({this.signedIn = false, this.mode = 'local', this.method = 'password'});

  bool signedIn, reachable = true;
  String mode;

  /// How the current session began.
  String method;
  String providerName = 'Pocket ID';
  bool providerReachable = true;

  /// Where the last provider sign-in should end.
  String? returnTo;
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
        method = 'password';
        _token++;
        return _session();
      case '/api/v1/auth/oidc/login/':
        if (mode == 'local') return _error(403, 'oidc_sign_in_disabled');
        if (!providerReachable) return _error(503, 'provider_unavailable');
        returnTo = (jsonDecode(sent) as Map<String, Object?>)['return_to'] as String?;
        return _json(200, {'authorization_url': 'https://id.example/authorize?state=s'});
      case '/api/v1/auth/logout/':
        final both = (jsonDecode(sent) as Map<String, Object?>)['include_provider'] == true;
        final leaves = signedIn && method == 'oidc' && both;
        signedIn = false;
        return _session({'logout_url': leaves ? 'http://localhost/auth/provider-logout' : null});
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

  ResponseBody _session([Map<String, Object?> more = const {}]) => _json(200, {
    'auth_mode': mode,
    'csrf_token': 'token-$_token',
    'user': signedIn ? user : null,
    'session_method': signedIn ? method : null,
    'oidc_provider_name': mode == 'local' ? null : providerName,
    ...more,
  });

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
  String at = '/',
  List<Locale> device = const [Locale('en', 'US')],
  Map<String, String> saved = const {},
  List<VehicleSummary> vehicles = const [],
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  page.savedPreferences
    ..clear()
    ..addAll(saved);
  page.openedLinks.clear();
  page.visitedPages.clear();
  tester.platformDispatcher
    ..defaultRouteNameTestValue = at
    ..localesTestValue = device
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: reducedMotion);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);

  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      dioProvider.overrideWithValue(Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = server),
      vehiclesProvider.overrideWithValue(vehicles),
    ],
  );
  addTearDown(container.dispose);
  if (!saved.containsKey('theme')) container.read(appearanceProvider.notifier).choose(theme);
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

Finder get providerButton => find.widgetWithText(TextButton, 'Sign in with Pocket ID');

Future<void> enterCredentials(WidgetTester tester, {String name = 'sari', String secret = password}) async {
  await tester.enterText(usernameField, name);
  await tester.enterText(passwordField, secret);
  await tester.pump();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await settle(tester);
}

Finder iconButton(SignalIcons icon) =>
    find.byWidgetPredicate((widget) => widget is RoundButton && widget.icon == icon, description: '$icon button');

Future<void> openSettings(WidgetTester tester) => tapVisible(tester, iconButton(SignalIcons.settings));

/// The browser's session history, driven by the same messages the web engine sends and receives.
class FakeBrowser {
  FakeBrowser(this.tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method != 'routeInformationUpdated') return null;
      final arguments = call.arguments as Map<Object?, Object?>;
      final entry = (arguments['uri']! as String, arguments['state']);
      if (arguments['replace'] == true) {
        _entries[_at] = entry;
      } else {
        _entries.replaceRange(++_at, _entries.length, [entry]);
      }
      return null;
    });
    page.browserBack = () => unawaited(_go(-1));
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null);
      page.browserBack = null;
    });
  }

  final WidgetTester tester;
  final List<(String, Object?)> _entries = [('about:blank', null), ('/', null)];
  int _at = 1;

  String get address => _entries[_at].$1;
  int get length => _entries.length - 1;
  bool get left => _at == 0;

  Future<void> back() => _step(-1);
  Future<void> forward() => _step(1);

  Future<void> _step(int by) async {
    unawaited(_go(by));
    await settle(tester);
  }

  Future<void> _go(int by) async {
    _at += by;
    if (left) return;
    final (uri, state) = _entries[_at];
    const codec = JSONMethodCodec();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      codec.encodeMethodCall(MethodCall('pushRouteInformation', {'location': uri, 'state': state})),
      null,
    );
  }
}
