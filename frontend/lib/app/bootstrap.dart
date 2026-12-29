import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/presentation/auth_controller.dart';
import 'app.dart';
import 'installation.dart';
import 'platform/page.dart';

/// Start behind the page's loading screen, which stays until the first frame. Asking for the
/// session first means that frame already shows the right screen, in the right language.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrls();
  final container = ProviderContainer(retry: (_, _) => null);
  await Future.wait([
    container.read(authControllerProvider.notifier).restore(),
    container.read(installationProvider.notifier).load(),
  ]);
  runApp(UncontrolledProviderScope(container: container, child: const OdometrixApp()));
}
