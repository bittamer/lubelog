import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/domain/auth_state.dart';
import '../features/auth/presentation/auth_controller.dart';
import 'appearance.dart';
import 'design/controls.dart';
import 'design/signal.dart';
import 'design/wordmark.dart';
import 'platform/page.dart';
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
    routerConfig: ref.watch(routerProvider),
    builder: (context, child) {
      paintPage(light: Theme.of(context).brightness == Brightness.light);
      // Without an answer from the server no route is right, so keep the address and wait here.
      return switch (ref.watch(authControllerProvider)) {
        Restoring() => const _StartScreen(failed: false),
        RestoreFailed() => const _StartScreen(failed: true),
        SignedOut() || SignedIn() => child!,
      };
    },
  );
}

class _StartScreen extends ConsumerWidget {
  const _StartScreen({required this.failed});
  final bool failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PageColumn(
    footer: const [],
    children: [
      const SizedBox(height: 20),
      const Align(alignment: Alignment.centerLeft, child: Wordmark(width: 132)),
      const SizedBox(height: Space.xl),
      if (failed) const Notice('Can’t reach Odometrix. Check your connection.', tone: NoticeTone.problem),
      const SizedBox(height: Space.lg),
      ActionButton(
        label: failed ? 'Try again' : 'Connecting…',
        onPressed: failed ? ref.read(authControllerProvider.notifier).restore : null,
      ),
    ],
  );
}
