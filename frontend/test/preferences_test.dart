import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/appearance.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/preferences.dart';
import 'package:odometrix/core/l10n/units.dart';

import 'support.dart';

void main() {
  testWidgets('the first visit follows the device language and falls back to English', (tester) async {
    for (final (device, title) in [
      (const [Locale('id', 'ID')], 'Masuk'),
      (const [Locale('fr'), Locale('id')], 'Masuk'),
      (const [Locale('en', 'GB'), Locale('id')], 'Sign in'),
      (const [Locale('fr')], 'Sign in'),
    ]) {
      await launch(tester, FakeServer(), device: device);
      expect(find.widgetWithText(TextButton, title), findsOneWidget, reason: '$device');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('saved choices win over the device', (tester) async {
    final container = await launch(
      tester,
      FakeServer(signedIn: true),
      saved: {'language': 'id', 'theme': 'light', kept('distance'): 'mi', kept('volume'): 'gallon'},
    );
    expect(find.text('Beranda'), findsOneWidget);
    expect(container.read(appearanceProvider), ThemeMode.light);
    expect(container.read(unitsProvider), const Units(distance: DistanceUnit.mi, volume: VolumeUnit.gallon));
  });

  testWidgets('the installation can name a language for everybody who chose none', (tester) async {
    final server = FakeServer()..installation['default_language'] = 'id';
    await launch(tester, server);
    expect(find.widgetWithText(TextButton, 'Masuk'), findsOneWidget);
    final saved = {...page.savedPreferences};
    await tester.pumpWidget(const SizedBox());

    // The next start knows it without an answer, and forgets it once the server says so.
    server.reachable = false;
    await launch(tester, server, saved: saved);
    expect(find.text('Coba lagi'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    server
      ..reachable = true
      ..installation['default_language'] = null;
    await launch(tester, server, saved: saved);
    expect(find.widgetWithText(TextButton, 'Sign in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    server.installation['default_language'] = 'id';
    await launch(tester, server, saved: {'language': 'en'});
    expect(find.widgetWithText(TextButton, 'Sign in'), findsOneWidget, reason: 'a person’s own choice wins');
  });

  testWidgets('unreadable saved values fall back instead of breaking the start', (tester) async {
    final container = await launch(
      tester,
      FakeServer(signedIn: true),
      saved: {'language': 'xx', 'theme': 'neon', kept('distance'): '', kept('volume'): 'barrel'},
    );
    expect(find.text('Home'), findsOneWidget);
    expect(container.read(appearanceProvider), ThemeMode.system);
    expect(container.read(unitsProvider), const Units());
  });

  testWidgets('Settings saves each choice and the example figures follow', (tester) async {
    await launch(tester, FakeServer(signedIn: true));
    await openSettings(tester);
    void shows(List<String> figures) {
      for (final figure in figures) {
        expect(find.text(figure.replaceAll(' ', '\u00a0')), findsOneWidget, reason: figure);
      }
    }

    shows(['18,742 km', '45.4 km/L', '5.9 km/kWh', 'Rp 3,064,000']);
    await tapVisible(tester, find.text('Bahasa Indonesia'));
    shows(['18.742 km', '45,4 km/L', '5,9 km/kWh', 'Rp 3.064.000']);
    await tapVisible(tester, find.text('mi'));
    await tapVisible(tester, find.text('gal (AS)'));
    shows(['11.646 mi', '106,8 mi/gal', '3,7 mi/kWh', 'Rp 3.064.000']);
    await tapVisible(tester, find.text('Terang'));
    // The copy of the notification choices has tests of its own.
    expect(page.savedPreferences.remove(kept('notifications')), isNotNull);
    expect(page.savedPreferences..remove('account'), {
      // Also without an account, for the loading and sign-in screens.
      'theme': 'light',
      'language': 'id',
      kept('theme'): 'light',
      kept('language'): 'id',
      kept('distance'): 'mi',
      kept('volume'): 'gallon',
    });
  });

  testWidgets('each account in one browser has choices of its own', (tester) async {
    await launch(
      tester,
      FakeServer(),
      saved: {'language': 'id', kept('language'): 'en', kept('distance'): 'mi', 'language@budi': 'id'},
      at: '/settings',
    );
    expect(find.widgetWithText(TextButton, 'Masuk'), findsOneWidget, reason: 'as whoever was here last');
    await enterCredentials(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Masuk'));
    await settle(tester);
    await openSettings(tester);
    expect(find.text('11,646\u00a0mi'), findsOneWidget);
    expect(page.savedPreferences['language'], 'en', reason: 'the next loading screen follows');
    await tester.pumpWidget(const SizedBox());

    final budi = FakeServer(signedIn: true);
    budi.user = {...budi.user, 'id': 'budi'};
    await launch(tester, budi, saved: {...page.savedPreferences}, at: '/settings');
    expect(find.text('18.742\u00a0km'), findsOneWidget);
  });

  testWidgets('a message already on screen changes language with the rest', (tester) async {
    final container = await launch(tester, FakeServer());
    await tester.tap(signInButton);
    await settle(tester);
    expect(find.text('Enter your username and password.'), findsOneWidget);
    container.read(languageProvider.notifier).choose(const Locale('id'));
    await tester.pumpAndSettle();
    expect(find.text('Isi nama pengguna dan kata sandi.'), findsOneWidget);
  });
}
