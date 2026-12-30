import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' show Powertrain;
import '../../../core/l10n/generated/strings.dart';
import '../../history/presentation/record_row.dart';
import '../domain/charging_provider.dart';
import '../domain/stats_providers.dart';

/// Per-vehicle recorded spending is comparable across powertrains.
class ChargingSection extends ConsumerWidget {
  const ChargingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context);
    final reports = ref.watch(chargingReportsProvider);
    final incomplete = ref.watch(statsHistoryIncompleteProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.md,
      children: [
        const SizedBox.shrink(),
        if (incomplete) Notice(s.statsIncompleteHistory, tone: NoticeTone.information),
        if (reports.isEmpty && !incomplete)
          Text(s.statsChargingEmpty, style: sans(15, color: Signal.of(context).muted)),
        if (reports.isNotEmpty) Text(s.statsChargingCosts, style: sans(18, weight: FontWeight.w600)),
        for (final report in reports) _VehicleEnergy(key: ValueKey(report.vehicle.id), report: report),
      ],
    );
  }
}

class _VehicleEnergy extends ConsumerStatefulWidget {
  const _VehicleEnergy({super.key, required this.report});
  final ChargingReport report;

  @override
  ConsumerState<_VehicleEnergy> createState() => _VehicleEnergyState();
}

class _VehicleEnergyState extends ConsumerState<_VehicleEnergy> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final f = ref.watch(formatsProvider);
    final signal = Signal.of(context);
    final (:vehicle, :distance, :usage, :sources) = widget.report;
    final muted = sans(13, color: signal.muted);
    final km = distance.distanceKm;
    final start = distance.coveredStart, end = distance.coveredEnd;
    final currency = usage.currency;
    final rate = usage.costPerKm == null ? null : f.costPerDistance(usage.cost!, currency!, km!);
    final efficiency = usage.kmPerKwh == null ? null : f.chargingEfficiency(km!, usage.kwh!);
    Widget line(String label, List<String> values) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(label, style: muted),
        Text(values.join(' · '), style: sans(15, weight: FontWeight.w600)),
      ],
    );
    return Well(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.sm,
          children: [
            Text(
              [vehicle.name, if (distance.archived) s.archived].join(' · '),
              style: sans(16, weight: FontWeight.w600),
            ),
            if (usage.cost case final total?)
              Text(f.exactMoney(total, currency!), style: reading(26, color: signal.ink)),
            if (rate != null) Text(rate, style: reading(20, color: signal.action)),
            if (usage.kwh != null || usage.chargingCost != null)
              line(s.charging, [
                if (usage.kwh case final kwh?) f.energy(kwh),
                if (usage.chargingCost case final cost?) f.exactMoney(cost, currency!),
              ]),
            if (usage.litres != null || usage.fuelCost != null)
              line(s.fuel, [
                if (usage.litres case final litres?) f.volume(litres),
                if (usage.fuelCost case final cost?) f.exactMoney(cost, currency!),
              ]),
            if (efficiency != null)
              Text(
                efficiency,
                style: sans(16, weight: FontWeight.w600, color: signal.action),
              ),
            if (vehicle.powertrain == Powertrain.plugInHybrid) Text(s.statsChargingMixed, style: muted),
            if (km != null && start != null && end != null)
              Text(
                [
                  distance.minimum ? s.atLeast(f.travelled(km)) : f.travelled(km),
                  start == end
                      ? s.statsCoveredSingle(f.date(start.iso))
                      : s.statsCoveredRange(f.date(start.iso), f.date(end.iso)),
                  if (distance.estimated) s.statsEstimatedBoundary,
                ].join(' · '),
                style: muted,
              ),
            if (usage.partial)
              Text(
                [
                  s.statsChargingPartial,
                  usage.matchedDistance ? s.statsChargingMissing : s.statsChargingUnmatched,
                ].join(' · '),
                style: muted,
              ),
            TextButton(
              key: ValueKey('charging-sources-${vehicle.id}'),
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(expanded ? s.statsChargingHide : s.statsChargingShow),
            ),
            if (expanded)
              for (final record in sources)
                RecordRow(record, key: ValueKey('charging-source-${record.clientId}'), vehicleName: null),
          ],
        ),
      ),
    );
  }
}
