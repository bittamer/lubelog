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

/// A vehicle as the server answers it, with only what every vehicle has unless [more] says otherwise.
Map<String, Object?> vehicle(
  String id,
  String name, {
  String type = 'car',
  String powertrain = 'combustion',
  bool archived = false,
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'garage_id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
  'name': name,
  'vehicle_class': type,
  'powertrain': powertrain,
  for (final text in ['make', 'model', 'license_plate', 'vin', 'notes', 'purchase_currency', 'sale_currency']) text: '',
  for (final value in [
    'year',
    'fuel_tank_litres',
    'battery_capacity_kwh',
    'purchased_at',
    'purchase_price',
    'purchase_odometer_km',
    'sold_at',
    'sale_price',
    'sale_odometer_km',
    'photo_version',
  ])
    value: null,
  'archived_at': archived ? '2026-12-28T03:00:00Z' : null,
  'created_at': '2026-12-01T03:00:00Z',
  'updated_at': '2026-12-01T03:00:00Z',
  ...more,
};

final avanza = vehicle('a', 'Avanza', more: {'year': 2022});
final xsr = vehicle('x', 'XSR 155', type: 'motorcycle');
final ioniq = vehicle('i', 'Ioniq 5', powertrain: 'battery_electric');
final outlander = vehicle('o', 'Outlander PHEV', powertrain: 'plug_in_hybrid');
final vario = vehicle('v', 'Vario 125', type: 'motorcycle', archived: true);

const password = 'synthetic-Passphrase-42';

/// A signed-in device as the server lists it. Times without a zone are local, so that goldens look
/// the same everywhere.
Map<String, Object?> device(
  String id,
  String label, {
  String method = 'password',
  bool current = false,
  bool shared = false,
  String seen = '2026-12-29T14:05:00',
}) => {
  'id': id,
  'method': method,
  'device_label': label,
  'is_shared_device': shared,
  'is_current': current,
  'established_at': '2026-12-01T09:00:00',
  'last_seen_at': seen,
  'expires_at': '2027-01-28T14:05:00',
};

/// Behaves like the Django endpoints, including the CSRF token that changes at sign-in.
class FakeServer implements HttpClientAdapter {
  FakeServer({
    this.signedIn = false,
    this.mode = 'local',
    this.method = 'password',
    List<Map<String, Object?>> vehicles = const [],
  }) : vehicles = [...vehicles];

  bool signedIn, reachable = true;
  String mode;

  /// How the current session began.
  String method;

  /// Whether the last proof of who is there is recent enough, and how to give a new one.
  bool proven = true;
  bool? hasPassword;
  bool linked = false;

  /// What the last sign-in said about the device.
  bool? sharedDevice;

  /// The one recovery link that works.
  String? recoveryToken;
  List<Map<String, Object?>> sessions = [
    device('s1', 'Chrome on Android', current: true),
    device('s2', 'Firefox on Linux', shared: true),
    device('s3', 'Safari on iPhone', seen: '2026-12-27T08:12:00'),
  ];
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

  /// Every vehicle, and the photo behind each one that has any.
  List<Map<String, Object?>> vehicles;
  final photos = <String, Uint8List>{};

  /// What to answer instead, by "METHOD last/segment", once.
  final refusals = <String, (int, Map<String, Object?>)>{};

  /// Requests that take effect although their answer gets lost, once.
  final lostAnswers = <String>{};
  final bodies = <String, Object?>{};
  final _submissions = <String, String>{};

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
    final sent = body == null ? '' : utf8.decode([await for (final chunk in body) ...chunk], allowMalformed: true);
    await gate?.future;
    if (!reachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
    if (options.method != 'GET' && options.headers['X-CSRFToken'] != 'token-$_token') {
      return _error(403, 'csrf_failed');
    }
    switch (options.path) {
      case '/api/v1/auth/session/':
        return _session();
      case '/api/v1/auth/login/':
        if (mode == 'oidc') return _error(403, 'password_sign_in_disabled');
        final {'username': name, 'password': secret, 'shared_device': shared} =
            jsonDecode(sent) as Map<String, Object?>;
        if (name != user['username'] || secret != password) return _error(401, 'invalid_credentials');
        sharedDevice = shared as bool?;
        signedIn = true;
        method = 'password';
        _token++;
        return _session();
      case '/api/v1/auth/oidc/login/':
        if (mode == 'local') return _error(403, 'oidc_sign_in_disabled');
        if (!providerReachable) return _error(503, 'provider_unavailable');
        final body = jsonDecode(sent) as Map<String, Object?>;
        returnTo = body['return_to'] as String?;
        sharedDevice = body['shared_device'] as bool?;
        return _json(200, {'authorization_url': 'https://id.example/authorize?state=s'});
      case '/api/v1/auth/oidc/reauthenticate/':
        if (!providerReachable) return _error(503, 'provider_unavailable');
        returnTo = (jsonDecode(sent) as Map<String, Object?>)['return_to'] as String?;
        return _json(200, {'authorization_url': 'https://id.example/authorize?prompt=login'});
      case '/api/v1/auth/reauthenticate/':
        if ((jsonDecode(sent) as Map<String, Object?>)['password'] != password) {
          return _error(401, 'invalid_credentials');
        }
        proven = true;
        return _session();
      case '/api/v1/auth/recovery/':
        final offered = (jsonDecode(sent) as Map<String, Object?>)['token'];
        if (recoveryToken == null || offered != recoveryToken) return _error(403, 'recovery_link_invalid');
        recoveryToken = null;
        signedIn = true;
        method = 'recovery';
        _token++;
        return _session();
      case '/api/v1/auth/password/':
        if (!proven) return _error(403, 'reauthentication_required');
        final body = jsonDecode(sent) as Map<String, Object?>;
        bodies['password'] = body;
        if (body['new_password'].toString().length < 12) {
          return _json(400, {
            'code': 'invalid',
            'detail': 'Some fields need attention.',
            'field_errors': {
              'new_password': ['This password is too short.'],
            },
          });
        }
        if (body['revoke_others'] == true) sessions = [sessions.first];
        _token++;
        return _session();
      case '/api/v1/auth/sessions/':
        return signedIn ? _json(200, {'sessions': sessions}) : _error(401, 'not_authenticated');
      case '/api/v1/auth/sessions/revoke-others/':
        if (!proven) return _error(403, 'reauthentication_required');
        sessions = [sessions.first];
        return _json(204, null);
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
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'vehicles', ...final rest]
        when garageId == garage['id']) {
      if (!signedIn) return _error(401, 'not_authenticated');
      final parts = rest.where((part) => part.isNotEmpty).toList();
      final short = '${options.method} ${parts.length > 1 ? parts.last : 'vehicle'}';
      if (refusals.remove(short) case (final status, final body)?) return _json(status, body);
      final answer = _vehicles(options, parts, sent);
      if (lostAnswers.remove(short)) {
        throw DioException.connectionError(requestOptions: options, reason: 'the answer was lost');
      }
      return answer;
    }
    if (options.uri.pathSegments case ['api', 'v1', 'auth', 'sessions', final id, '']) {
      if (!proven) return _error(403, 'reauthentication_required');
      if (!sessions.any((session) => session['id'] == id)) return _error(404, 'not_found');
      sessions = [...sessions.where((session) => session['id'] != id)];
      return _json(204, null);
    }
    return _error(404, 'not_found');
  }

  ResponseBody _vehicles(RequestOptions options, List<String> parts, String sent) {
    if (parts.isEmpty) {
      if (options.method == 'GET') {
        return _json(200, {
          'vehicles': [
            for (final entry in vehicles)
              if (entry['archived_at'] == null || options.uri.queryParameters['include_archived'] == 'true') entry,
          ],
        });
      }
      final body = jsonDecode(sent) as Map<String, Object?>;
      bodies['create'] = body;
      final submission = body.remove('submission_id')! as String;
      final known = _submissions[submission];
      if (known == null) {
        _submissions[submission] = 'new-${_submissions.length + 1}';
        vehicles = [...vehicles, vehicle(_submissions[submission]!, '', more: body)];
      }
      return _json(201, vehicles.firstWhere((entry) => entry['id'] == _submissions[submission]));
    }
    final at = vehicles.indexWhere((entry) => entry['id'] == parts.first);
    if (at < 0) return _error(404, 'not_found');
    ResponseBody change(Map<String, Object?> values) {
      vehicles = [...vehicles]..[at] = {...vehicles[at], ...values};
      return _json(200, vehicles[at]);
    }

    switch ((options.method, parts.skip(1).firstOrNull)) {
      case ('GET', 'photo'):
        final photo = photos[parts.first];
        if (photo == null) return _error(404, 'not_found');
        return ResponseBody.fromBytes(
          photo,
          200,
          headers: {
            'content-type': ['image/jpeg'],
          },
        );
      case ('PUT', 'photo'):
        photos[parts.first] = smallPhoto;
        return change({'photo_version': '3f0c4dfc-0f5e-4a56-9d5c-${'${requests.length}'.padLeft(12, '0')}'});
      case ('DELETE', 'photo'):
        photos.remove(parts.first);
        return change({'photo_version': null});
      case ('PATCH', null):
        final body = jsonDecode(sent) as Map<String, Object?>;
        bodies['edit'] = body;
        return change(body);
      case ('POST', 'archive'):
        return change({'archived_at': '2026-12-29T03:00:00Z'});
      case ('POST', 'unarchive'):
        return change({'archived_at': null});
    }
    if (!proven) return _error(403, 'reauthentication_required');
    vehicles = [...vehicles]..removeAt(at);
    return _json(204, null);
  }

  ResponseBody _session([Map<String, Object?> more = const {}]) => _json(200, {
    'auth_mode': mode,
    'csrf_token': 'token-$_token',
    'user': signedIn ? user : null,
    'session_method': signedIn ? method : null,
    'is_shared_device': signedIn && sharedDevice == true,
    'reauthenticated_at': signedIn ? '2026-12-29T07:00:00Z' : null,
    'recently_authenticated': signedIn && proven,
    'can_use_password': signedIn && (hasPassword ?? (method == 'password' && mode != 'oidc')),
    'can_use_provider': signedIn && mode != 'local' && (linked || method == 'oidc'),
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

/// A small sunset for the photo tests.
final smallPhoto = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAACAAAAAUEAIAAAAzY3RbAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAAGYk'
  'tHRP///////wlY99wAAAAHdElNRQfqDB0JHAWFRGJaAAAAJXRFWHRkYXRlOmNyZWF0ZQAyMDI2LTEyLTI5VDA5OjI4OjA1KzAwOjAw+O9DpgAA'
  'ACV0RVh0ZGF0ZTptb2RpZnkAMjAyNi0xMi0yOVQwOToyODowNSswMDowMImy+xoAAAAodEVYdGRhdGU6dGltZXN0YW1wADIwMjYtMTItMjlUMD'
  'k6Mjg6MDUrMDA6MDDep9rFAAAAYUlEQVRIx+2XsQ0AIAgENTE6tqs4gPb2sBSFxiEsyBmZgMs/8MRaW5szYCsV2cPMu40bAF1sgIxXQHZnAyhe'
  'AfoM8BXAA8AtVBS+hR64A3wLwQHoFsr0MMfPQnQL/X/AuQ4HEleavd4XVgAAAABJRU5ErkJggg==',
);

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
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  page.savedPreferences
    ..clear()
    ..addAll(saved);
  page.openedLinks.clear();
  page.visitedPages.clear();
  page.nextPhoto = null;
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

/// Wait until every photo on the screen is decoded, however long that takes.
Future<void> showPhotos(WidgetTester tester) async {
  for (final photo in find.byType(Image, skipOffstage: false).evaluate().toList()) {
    await tester.runAsync(() => precacheImage((photo.widget as Image).image, photo));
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
