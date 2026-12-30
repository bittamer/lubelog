import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../domain/stats_providers.dart';
import 'charging_section.dart';
import 'distance_tab.dart';
import 'fuel_stats.dart';
import 'maintenance_tab.dart';
import 'period_picker_sheet.dart';
import 'spend_tab.dart';

/// Stats shell with Costs, Energy, Distance and Maintenance tabs, persisted period selector,
/// and All-vehicles active-only toggle.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final tab = ref.watch(statsTabProvider);
    final selection = ref.watch(statsPeriodProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    final activeOnly = ref.watch(statsActiveOnlyProvider);

    return PageBody(
      children: [
        PageTitle(
          strings.stats,
          action: RoundButton(
            icon: SignalIcons.save,
            label: strings.exportStats,
            strong: true,
            onPressed: () => openSheet(context, Sheet.export, Routes.stats),
          ),
        ),
        const SizedBox(height: Space.md),
        _StatsTabBar(selected: tab, onSelected: (next) => ref.read(statsTabProvider.notifier).choose(next)),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _ControlPill(
              key: const ValueKey('stats-period-button'),
              icon: SignalIcons.date,
              label: periodSelectionLabel(selection, strings, formats),
              trailing: SignalIcons.down,
              onPressed: () => showPeriodPickerSheet(context, ref),
            ),
            if (chosen == null)
              Semantics(
                toggled: activeOnly,
                child: _ControlPill(
                  key: const ValueKey('stats-active-only-toggle'),
                  icon: SignalIcons.check,
                  label: strings.statsActiveOnly,
                  active: activeOnly,
                  onPressed: () => ref.read(statsActiveOnlyProvider.notifier).toggle(),
                ),
              ),
          ],
        ),
        switch (tab) {
          StatsTab.distance => const DistanceTab(),
          StatsTab.costs => const SpendTab(),
          StatsTab.energy => const ChargingSection(),
          StatsTab.maintenance => const MaintenanceTab(),
        },
        if (tab == StatsTab.energy) const FuelStats(),
      ],
    );
  }
}

String statsTabLabel(StatsTab tab, Strings strings) => switch (tab) {
  StatsTab.costs => strings.statsTabCosts,
  StatsTab.energy => strings.statsTabEnergy,
  StatsTab.distance => strings.statsTabDistance,
  StatsTab.maintenance => strings.statsTabMaintenance,
};

class _StatsTabBar extends StatelessWidget {
  const _StatsTabBar({required this.selected, required this.onSelected});

  final StatsTab selected;
  final ValueChanged<StatsTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    const tabs = [StatsTab.costs, StatsTab.energy, StatsTab.distance, StatsTab.maintenance];

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoRows = constraints.maxWidth < MediaQuery.textScalerOf(context).scale(330);
        Widget button(StatsTab tab) {
          final on = tab == selected;
          return Semantics(
            selected: on,
            inMutuallyExclusiveGroup: true,
            child: TextButton(
              key: ValueKey('stats-tab-${tab.name}'),
              onPressed: () => onSelected(tab),
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size(0, touchTarget - 2)),
                padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
                backgroundColor: WidgetStatePropertyAll(on ? signal.panel : const Color(0x00000000)),
                foregroundColor: WidgetStatePropertyAll(on ? signal.ink : signal.muted),
                overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
                textStyle: WidgetStatePropertyAll(sans(13, weight: on ? FontWeight.w600 : FontWeight.w500)),
                shape: WidgetStateProperty.resolveWith(
                  (states) => RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                    side: states.contains(WidgetState.focused)
                        ? BorderSide(color: signal.ink, width: 2)
                        : on
                        ? BorderSide(color: signal.action)
                        : BorderSide.none,
                  ),
                ),
              ),
              child: Text(statsTabLabel(tab, strings), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          );
        }

        return DecoratedBox(
          decoration: BoxDecoration(
            color: signal.well,
            borderRadius: Radii.control,
            border: Border.all(color: signal.edge),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: twoRows
                ? Column(
                    spacing: 2,
                    children: [
                      Row(
                        children: [
                          Expanded(child: button(tabs[0])),
                          Expanded(child: button(tabs[1])),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(child: button(tabs[2])),
                          Expanded(child: button(tabs[3])),
                        ],
                      ),
                    ],
                  )
                : Row(children: [for (final tab in tabs) Expanded(child: button(tab))]),
          ),
        );
      },
    );
  }
}

class _ControlPill extends StatelessWidget {
  const _ControlPill({
    super.key,
    required this.icon,
    required this.label,
    this.trailing,
    this.active = false,
    required this.onPressed,
  });

  final SignalIcons icon;
  final String label;
  final SignalIcons? trailing;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs)),
        backgroundColor: WidgetStatePropertyAll(signal.panel),
        foregroundColor: WidgetStatePropertyAll(active || trailing != null ? signal.ink : signal.muted),
        overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: Radii.control,
            side: states.contains(WidgetState.focused)
                ? BorderSide(color: signal.ink, width: 2)
                : active
                ? BorderSide(color: signal.action, width: 1.5)
                : BorderSide(color: signal.line),
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          SignalIcon(icon, size: 17, color: active || trailing != null ? signal.action : signal.muted),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(14, weight: active || trailing != null ? FontWeight.w600 : FontWeight.w500),
            ),
          ),
          if (trailing case final t?) SignalIcon(t, size: 16, color: signal.muted),
        ],
      ),
    );
  }
}
