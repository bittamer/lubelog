import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/generated/strings.dart';
import '../features/auth/domain/auth_state.dart';
import '../features/auth/presentation/auth_controller.dart';
import 'appearance.dart';
import 'design/controls.dart';
import 'design/signal.dart';
import 'design/wordmark.dart';
import 'platform/page.dart';
import 'preferences.dart';
import 'router.dart';

class OdometrixApp extends ConsumerWidget {
  const OdometrixApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'Odometrix',
    debugShowCheckedModeBanner: false,
    theme: signalTheme(Brightness.light),
    darkTheme: signalTheme(Brightness.dark),
    themeMode: ref.watch(appearanceProvider),
    themeAnimationStyle: AnimationStyle.noAnimation,
    locale: ref.watch(languageProvider),
    localizationsDelegates: Strings.localizationsDelegates,
    supportedLocales: Strings.supportedLocales,
    routerConfig: ref.watch(routerConfigProvider),
    builder: (context, child) {
      paintPage(
        light: Theme.of(context).brightness == Brightness.light,
        language: Localizations.localeOf(context).languageCode,
      );
      // Without an answer from the server, or copies to open, no route is right, so keep the address and wait here.
      return switch (ref.watch(authControllerProvider)) {
        Restoring() => const _StartScreen(),
        RestoreFailed(:final locked) => _StartScreen(
          problem: (strings) => locked ? strings.copyLocked : strings.cantConnect,
        ),
        SignedOut() || SignedIn() => child!,
      };
    },
  );
}

class _StartScreen extends ConsumerWidget {
  const _StartScreen({this.problem});
  final String Function(Strings strings)? problem;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PageColumn(
    footer: const [],
    children: [
      const SizedBox(height: 20),
      const Align(alignment: Alignment.centerLeft, child: Wordmark(width: 132)),
      const SizedBox(height: Space.xl),
      if (problem case final problem?) Notice(problem(Strings.of(context)), tone: NoticeTone.problem),
      const SizedBox(height: Space.lg),
      ActionButton(
        label: problem == null ? Strings.of(context).connecting : Strings.of(context).tryAgain,
        onPressed: problem == null ? null : ref.read(authControllerProvider.notifier).restore,
      ),
    ],
  );
}
