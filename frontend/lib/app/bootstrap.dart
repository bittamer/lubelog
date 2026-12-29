import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/presentation/auth_controller.dart';
import 'app.dart';
import 'platform/page.dart';

/// Start behind the page's loading screen, which stays until the first frame. Asking for the
/// session first means that frame already shows the right screen.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrls();
  final container = ProviderContainer(retry: (_, _) => null);
  await container.read(authControllerProvider.notifier).restore();
  runApp(UncontrolledProviderScope(container: container, child: const OdometrixApp()));
}
