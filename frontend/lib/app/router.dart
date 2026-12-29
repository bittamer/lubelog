import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/domain/auth_state.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/presentation/home_screen.dart';
import '../features/auth/presentation/sign_in_screen.dart';

abstract final class Routes {
  static const home = '/';
  static const signIn = '/sign-in';
}

final routerProvider = Provider<GoRouter>((ref) {
  final navigator = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: navigator,
    redirect: (context, state) {
      final signingIn = state.matchedLocation == Routes.signIn;
      return switch (ref.read(authControllerProvider)) {
        SignedOut() when !signingIn => Routes.signIn,
        SignedIn() when signingIn => Routes.home,
        _ => null,
      };
    },
    onException: (context, state, router) => router.go(Routes.home),
    routes: [
      GoRoute(
        path: Routes.home,
        pageBuilder: (context, state) => const NoTransitionPage(child: HomeScreen()),
      ),
      GoRoute(
        path: Routes.signIn,
        pageBuilder: (context, state) => const NoTransitionPage(child: SignInScreen()),
      ),
    ],
  );
  ref
    ..onDispose(router.dispose)
    ..listen(authControllerProvider, (previous, next) {
      final context = navigator.currentContext;
      if (context == null || previous.runtimeType == next.runtimeType) return;
      // Replace the history entry. Otherwise Back returns to a page that redirects forward again.
      Router.neglect(context, router.refresh);
    });
  return router;
});
