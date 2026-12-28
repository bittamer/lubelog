import 'dart:convert';

import 'package:flutter/widgets.dart' show EditableText, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:odometrix_auth_prototype/app.dart';
import 'package:odometrix_auth_prototype/auth_api.dart';
import 'package:odometrix_auth_prototype/auth_controller.dart';
import 'package:odometrix_auth_prototype/browser.dart';

class FakeBrowser implements Browser {
  FakeBrowser([String path = '/'])
    : location = Uri.parse('https://app.example.test$path');

  @override
  Uri location;
  final storage = <String, String>{};
  final visits = <String>[];
  void Function()? comeBack;

  @override
  void navigate(String url) => visits.add(url);
  @override
  void replaceAddress(String path) => location = location.resolve(path);
  @override
  Iterable<String> get keys => storage.keys;
  @override
  String? read(String key) => storage[key];
  @override
  void write(String key, String value) => storage[key] = value;
  @override
  void remove(String key) => storage.remove(key);
  @override
  void onReturn(void Function() callback) => comeBack = callback;
}

/// Imitates the server's contract: a session, a rotating CSRF token and a garage.
class FakeServer {
  String? account;
  String csrf = 'one';
  String garage = 'My garage';
  bool down = false;
  bool providerDown = false;
  bool recent = true;
  final requests = <http.Request>[];

  Future<http.Response> handle(http.Request request) async {
    if (down) throw http.ClientException('refused');
    requests.add(request);
    final path = request.url.path;
    if (request.method != 'GET' && request.headers['X-CSRFToken'] != csrf) {
      return reply({'code': 'csrf_failed'}, 403);
    }
    if (path.endsWith('/auth/session')) {
      return reply({
        'csrf_token': csrf,
        'account': account == null
            ? null
            : {'id': account, 'display_name': 'Name $account', 'email': ''},
        if (account != null)
          'session': {
            'kind': 'personal',
            'expires_at': 2000000000,
            'recently_authenticated': recent,
          },
      });
    }
    if (path.endsWith('/auth/login')) {
      return providerDown
          ? reply({'code': 'provider_unavailable'}, 503)
          : reply({'authorization_url': 'https://id.example.test/authorize'});
    }
    if (path.endsWith('/auth/logout')) {
      account = null;
      return reply({'redirect': null});
    }
    if (account == null) return reply({'code': 'not_authenticated'}, 401);
    if (path.endsWith('/revoke-others')) {
      return recent
          ? reply({'revoked': 1})
          : reply({'code': 'reauthentication_required'}, 403);
    }
    if (request.method == 'PATCH') {
      garage = (jsonDecode(request.body) as Map)['name'] as String;
    }
    return reply({'name': garage});
  }

  static http.Response reply(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
}

void main() {
  late FakeServer server;
  late FakeBrowser browser;
  late AuthController controller;

  Future<void> open(WidgetTester tester, [String path = '/']) async {
    browser.location = Uri.parse('https://app.example.test$path');
    controller = AuthController(
      AuthApi(MockClient(server.handle), browser.location),
      browser,
    );
    await controller.start();
    await tester.pumpWidget(
      const SizedBox(),
    ); // A page load starts from nothing.
    await tester.pumpWidget(AuthPrototypeApp(controller: controller));
    await tester.pumpAndSettle();
  }

  setUp(() {
    server = FakeServer();
    browser = FakeBrowser();
  });

  testWidgets('sign-in leaves for the provider and names the return page', (
    tester,
  ) async {
    await open(tester, '/settings?tab=devices');
    await tester.tap(find.text('Sign in with Pocket ID'));
    await tester.pumpAndSettle();
    expect(browser.visits, ['https://id.example.test/authorize']);
    expect(
      jsonDecode(server.requests.last.body),
      containsPair('next', '/settings?tab=devices'),
    );
  });

  testWidgets('a refused sign-in is explained and leaves a clean address', (
    tester,
  ) async {
    await open(tester, '/settings?tab=devices&auth_error=access_denied');
    expect(find.textContaining('Sign-in was cancelled'), findsOneWidget);
    expect(browser.location.toString(), endsWith('/settings?tab=devices'));
  });

  testWidgets('a provider outage keeps the app open and allows a retry', (
    tester,
  ) async {
    server.providerDown = true;
    await open(tester);
    await tester.tap(find.text('Sign in with Pocket ID'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pocket ID is not answering'), findsOneWidget);
    server.providerDown = false;
    await tester.tap(find.text('Sign in with Pocket ID'));
    await tester.pumpAndSettle();
    expect(browser.visits, hasLength(1));
  });

  testWidgets('an unsaved edit survives expiry and returns to its account', (
    tester,
  ) async {
    server.account = 'alice';
    await open(tester);
    await tester.enterText(find.byType(EditableText), 'Weekend cars');
    server.account = null;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your session ended'), findsOneWidget);
    expect(find.textContaining('Unsaved changes are kept'), findsOneWidget);
    expect(server.garage, 'My garage');

    server.account = 'alice';
    await open(tester);
    expect(find.text('Weekend cars'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Saved.'), findsOneWidget);
    expect(server.garage, 'Weekend cars');
    expect(controller.hasDraft, isFalse);
  });

  testWidgets('another account cannot see or overwrite the kept edit', (
    tester,
  ) async {
    browser.write('odx.draft.alice', 'Alice only');
    server.account = 'bob';
    await open(tester);
    expect(find.text('Alice only'), findsNothing);
    expect(find.textContaining('from another account'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Bob only');
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and sign out'));
    await tester.pumpAndSettle();
    expect(browser.read('odx.draft.alice'), 'Alice only');
    expect(browser.read('odx.draft.bob'), isNull);
  });

  testWidgets('a change of account during CSRF refresh stops the save', (
    tester,
  ) async {
    server.account = 'alice';
    await open(tester);
    await tester.enterText(find.byType(EditableText), 'Alice only');
    server.account = 'bob';
    server.csrf = 'two';
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(server.garage, 'My garage');
    expect(browser.read('odx.draft.alice'), 'Alice only');
    expect(controller.account, isNull);
  });

  testWidgets('signing out with an unsaved edit asks first', (tester) async {
    server.account = 'alice';
    await open(tester);
    await tester.enterText(find.byType(EditableText), 'Weekend cars');
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.account, 'alice');
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and sign out'));
    await tester.pumpAndSettle();
    expect(find.text('You are signed out.'), findsOneWidget);
    expect(controller.hasDraft, isFalse);
  });

  testWidgets('a CSRF token rotated by another tab is refreshed once', (
    tester,
  ) async {
    server.account = 'alice';
    await open(tester);
    server.csrf = 'two';
    await tester.enterText(find.byType(EditableText), 'Weekend cars');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(server.garage, 'Weekend cars');
  });

  testWidgets('returning to a cached page rechecks the session', (
    tester,
  ) async {
    server.account = 'alice';
    await open(tester);
    server.account = null;
    browser.comeBack!();
    await tester.pumpAndSettle();
    expect(find.text('Signed in as Name alice'), findsNothing);
    expect(find.text('Sign in with Pocket ID'), findsOneWidget);
  });

  testWidgets('an unreachable server is not shown as signed out', (
    tester,
  ) async {
    server.account = 'alice';
    server.down = true;
    await open(tester);
    expect(find.text('Sign in with Pocket ID'), findsNothing);
    server.down = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Signed in as Name alice'), findsOneWidget);
  });

  testWidgets('a sensitive action offers re-authentication', (tester) async {
    server
      ..account = 'alice'
      ..recent = false;
    await open(tester);
    await tester.tap(find.text('Sign out other devices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm with Pocket ID'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(server.requests.last.body),
      containsPair('reauthenticate', true),
    );
  });

  testWidgets('a recovery token leaves the address bar at once', (
    tester,
  ) async {
    await open(tester, '/recover#secret-token');
    expect(browser.location.toString(), isNot(contains('secret-token')));
    expect(find.text('Use recovery link'), findsOneWidget);
  });
}
