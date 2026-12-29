import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/sheet.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../garage/domain/vehicle_choice.dart';

enum RecordKind {
  fuel(SignalIcons.fuel),
  charging(SignalIcons.charging),
  maintenance(SignalIcons.care),
  expense(SignalIcons.expense),
  odometer(SignalIcons.odometer),
  note(SignalIcons.note);

  const RecordKind(this.icon);
  final SignalIcons icon;

  (String, String) describe(Strings strings) => switch (this) {
    fuel => (strings.fuel, strings.fuelHint),
    charging => (strings.charging, strings.chargingHint),
    maintenance => (strings.maintenance, strings.maintenanceHint),
    expense => (strings.expense, strings.expenseHint),
    odometer => (strings.odometer, strings.odometerHint),
    note => (strings.note, strings.noteHint),
  };
}

/// The kinds of record. The forms behind them arrive with issues #12 to #22, so for now a choice
/// says it cannot be logged instead of pretending to save.
class AddSheet extends ConsumerStatefulWidget {
  const AddSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends ConsumerState<AddSheet> {
  RecordKind? _asked;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final empty = ref.watch(vehiclesProvider).isEmpty;
    final chosen = ref.watch(chosenVehicleProvider);
    return SheetFrame(
      state: widget.state,
      title: (strings) => strings.addTitle,
      builder: (context, strings, close) => [
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.well,
            borderRadius: Radii.control,
            border: Border.all(color: signal.edge),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: Space.md),
            child: Row(
              spacing: 10,
              children: [
                SignalIcon(SignalIcons.garage, color: signal.ink),
                Expanded(
                  child: Text(
                    empty ? strings.noVehicles : chosen?.name ?? strings.allVehicles,
                    style: sans(15, color: signal.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.md),
        if (_asked case final kind?)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Notice(strings.captureLater(kind.describe(strings).$1), tone: NoticeTone.information),
          ),
        for (final kind in RecordKind.values)
          ActionRow(
            leading: kind.icon,
            title: kind.describe(strings).$1,
            subtitle: kind.describe(strings).$2,
            onPressed: () => setState(() => _asked = kind),
          ),
      ],
    );
  }
}
