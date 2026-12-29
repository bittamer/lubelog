import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../data/garage_repository.dart';

/// The garage an owner returns to: its name, its currency and what they may do there.
class PersonalGaragePanel extends ConsumerWidget {
  const PersonalGaragePanel({super.key, required this.accountId});
  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final garage = personalGarageProvider(accountId);
    return switch (ref.watch(garage)) {
      AsyncValue(:final value?) => _panel(value.name, value.currency, switch (value.role) {
        GarageRole.owner => 'Owner',
        GarageRole.member => 'Member',
        GarageRole.viewer => 'Viewer',
      }),
      // The same height as the answer, so nothing below it jumps.
      AsyncValue(isLoading: true) => _panel('Opening…', '', ''),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Notice('Can’t open your garage. Check your connection.', tone: NoticeTone.problem),
          const SizedBox(height: Space.md),
          ActionButton(label: 'Try again', style: ActionStyle.outlined, onPressed: () => ref.invalidate(garage)),
        ],
      ),
    };
  }

  static Widget _panel(String name, String currency, String role) =>
      FactPanel(label: 'Your garage', title: name, facts: {'Currency': currency, 'Your role': role});
}
