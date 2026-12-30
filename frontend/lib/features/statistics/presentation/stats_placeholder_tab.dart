import 'package:flutter/widgets.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/stats_providers.dart';

/// Modular placeholder for sibling Stats tabs (Costs #30, Energy #31/#32, Maintenance #33).
class StatsPlaceholderTab extends StatelessWidget {
  const StatsPlaceholderTab({super.key, required this.tab});

  final StatsTab tab;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final (icon, heading, text) = switch (tab) {
      StatsTab.costs => (SignalIcons.expense, strings.statsTabCosts, strings.statsCostsPlaceholder),
      StatsTab.energy => (SignalIcons.fuel, strings.statsTabEnergy, strings.statsEnergyPlaceholder),
      StatsTab.maintenance => (SignalIcons.care, strings.statsTabMaintenance, strings.statsMaintenancePlaceholder),
      StatsTab.distance => (SignalIcons.odometer, strings.statsTabDistance, strings.statsEmpty),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: EmptyNote(icon: icon, heading: heading, text: text),
    );
  }
}
