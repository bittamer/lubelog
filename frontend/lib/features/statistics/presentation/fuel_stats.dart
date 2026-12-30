import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart' show Powertrain, FillEnum;
import '../../../core/l10n/generated/strings.dart';
import '../domain/fuel_economy.dart';
import '../domain/fuel_provider.dart';
import '../domain/stats_providers.dart';

class FuelStats extends ConsumerWidget {
  const FuelStats({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context);
    if (!ref.watch(statsVehiclesProvider).any((v) => v.powertrain != Powertrain.batteryElectric)) {
      return const SizedBox.shrink();
    }
    final results = ref.watch(statsFuelProvider);
    final incomplete = ref.watch(statsHistoryIncompleteProvider);
    final formats = ref.watch(formatsProvider);
    String grade(String? value) => value == null
        ? s.statsFuelMixed
        : value.isEmpty
        ? s.statsFuelUnnamed
        : value;
    Widget source(FuelPurchase fill, String label, {bool opening = false, bool price = false}) {
      final litres = fill.litres;
      return TextButton(
        onPressed: () => openRecord(context, fill.id),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formats.moment(fill.at),
                    style: sans(14, color: signal.ink, weight: FontWeight.w600),
                  ),
                  Text(
                    [
                      label,
                      grade(fill.fuel.grade),
                      if (!opening && litres != null) formats.volume(litres),
                      if (price && litres != null) formats.fuelUnitPrice(fill.pricedAmount!, fill.currency, litres)!,
                    ].join(' · '),
                    style: sans(13, color: signal.muted),
                  ),
                ],
              ),
            ),
            SignalIcon(SignalIcons.right, size: 18, color: signal.action),
          ],
        ),
      );
    }

    Widget economy(String label, FuelSummary group) {
      return _Result(
        label: label,
        value: formats.fuelEfficiency(group.distanceKm!, group.litres!)!,
        detail: '${formats.travelled(group.distanceKm!)} · ${formats.volume(group.litres!)}',
        sources: () => [
          for (final interval in group.intervals.reversed) ...[
            Text(
              '${formats.travelled(interval.distanceKm)} · ${formats.volume(interval.litres)} · ${formats.fuelEfficiency(interval.distanceKm, interval.litres)}',
              style: reading(17, color: signal.ink),
            ),
            for (final (index, fill) in interval.fills.indexed)
              source(
                fill,
                index == 0
                    ? s.statsFuelOpening
                    : index == interval.fills.length - 1
                    ? s.statsFuelClosing
                    : fill.fuel.fill == FillEnum.partial
                    ? s.fillPartial
                    : s.fillUnknown,
                opening: index == 0,
              ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.md,
      children: [
        const SizedBox.shrink(),
        Text(
          s.statsFuelEconomy,
          style: sans(19, weight: FontWeight.w600, color: signal.ink),
        ),
        if (incomplete) Notice(s.statsIncompleteHistory, tone: NoticeTone.information),
        if (results.isEmpty && !incomplete) Text(s.statsEmpty, style: sans(14, color: signal.muted)),
        for (final entry in results.entries)
          Well(
            key: ValueKey(entry.key.id),
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.sm,
                children: [
                  Text(
                    entry.key.name,
                    style: sans(17, weight: FontWeight.w600, color: signal.ink),
                  ),
                  if (entry.value.intervals.isNotEmpty) ...[
                    Text(s.statsFuelPeriod, style: sans(13, color: signal.muted)),
                    if (entry.value.byGrade.length > 1) economy(s.statsFuelAll, entry.value),
                    for (final group in entry.value.byGrade.entries) economy(grade(group.key), group.value),
                  ] else if (entry.key.powertrain == Powertrain.plugInHybrid)
                    Text(s.statsFuelHybrid, style: sans(14, color: signal.muted))
                  else if (!incomplete)
                    Text(s.statsFuelSparse, style: sans(14, color: signal.muted)),
                  if (entry.value.prices.isNotEmpty) ...[
                    Text(
                      s.statsFuelPrice,
                      style: sans(15, weight: FontWeight.w600, color: signal.ink),
                    ),
                    for (final price in entry.value.prices)
                      _Result(
                        label: grade(price.grade),
                        value: formats.fuelUnitPrice(price.amount, price.currency, price.litres)!,
                        detail: formats.volume(price.litres),
                        sources: () => [
                          for (final fill in price.fills.reversed) source(fill, s.fuelPrice, price: true),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Result extends StatefulWidget {
  const _Result({required this.label, required this.value, required this.detail, required this.sources});
  final String label, value, detail;
  final List<Widget> Function() sources;
  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: expanded,
          child: TextButton(
            onPressed: () => setState(() => expanded = !expanded),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: sans(14, color: signal.ink, weight: FontWeight.w600),
                      ),
                      Text(widget.value, style: reading(24, color: signal.ink)),
                      Text(widget.detail, style: sans(13, color: signal.muted)),
                    ],
                  ),
                ),
                SignalIcon(expanded ? SignalIcons.up : SignalIcons.down, color: signal.action),
              ],
            ),
          ),
        ),
        if (expanded) ...widget.sources(),
      ],
    );
  }
}
