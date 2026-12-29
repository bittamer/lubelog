import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../data/garage_repository.dart';

/// The garage an owner returns to: its name, its currency and what they may do there.
class PersonalGaragePanel extends ConsumerWidget {
  const PersonalGaragePanel({super.key, required this.accountId});
  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final garage = personalGarageProvider(accountId);
    FactPanel panel(String name, String currency, String role) =>
        FactPanel(label: strings.yourGarage, title: name, facts: {strings.currency: currency, strings.yourRole: role});
    return switch (ref.watch(garage)) {
      AsyncValue(:final value?) => panel(value.name, value.currency, switch (value.role) {
        GarageRole.owner => strings.roleOwner,
        GarageRole.member => strings.roleMember,
        GarageRole.viewer => strings.roleViewer,
      }),
      // The same height as the answer, so nothing below it jumps.
      AsyncValue(isLoading: true) => panel(strings.opening, '', ''),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Notice(strings.garageUnreachable, tone: NoticeTone.problem),
          const SizedBox(height: Space.md),
          ActionButton(label: strings.tryAgain, style: ActionStyle.outlined, onPressed: () => ref.invalidate(garage)),
        ],
      ),
    };
  }
}
