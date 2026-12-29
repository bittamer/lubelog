import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/drums.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/presentation/personal_garage_panel.dart';

/// Home before there is a vehicle. The overview and vehicle dashboards replace it.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final auth = ref.watch(authControllerProvider);
    return PageBody(
      inset: Space.sm,
      children: [
        const SizedBox(height: 2),
        Well(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 34, 20, 30),
            child: Column(
              children: [
                const BlankDrums(),
                const SizedBox(height: 22),
                Semantics(
                  header: true,
                  child: Text(
                    strings.noVehicles,
                    textAlign: TextAlign.center,
                    style: sans(20, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                  ),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 290),
                  child: Text(
                    strings.homeEmpty,
                    textAlign: TextAlign.center,
                    style: sans(15, color: signal.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (auth is SignedIn) ...[const SizedBox(height: Space.lg), PersonalGaragePanel(accountId: auth.user.id)],
      ],
    );
  }
}
