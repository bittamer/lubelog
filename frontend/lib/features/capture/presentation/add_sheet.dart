import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';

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

  /// Picked in this sheet. The page underneath keeps its own choice.
  String? _picked;
  bool _picking = false;

  static bool _applies(RecordKind kind, Vehicle vehicle) => switch (kind) {
    RecordKind.fuel => vehicle.powertrain.takesFuel,
    RecordKind.charging => vehicle.powertrain.plugsIn,
    _ => true,
  };

  void _pick(Vehicle vehicle) {
    rememberVehicle(vehicle.id);
    setState(() {
      _picked = vehicle.id;
      _picking = false;
      _asked = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final list = ref.watch(vehicleListProvider);
    final active = ref.watch(vehiclesProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    final target = chosen ?? active.where((vehicle) => vehicle.id == _picked).firstOrNull ?? lastUsedVehicle(active);
    return SheetFrame(
      state: widget.state,
      title: (strings) => strings.addTitle,
      builder: (context, strings, close) {
        if (!list.hasValue) return const [VehiclesNotReady()];
        if (target == null) {
          return [
            Text(strings.addNeedsVehicle, style: sans(15, color: signal.muted)),
            const SizedBox(height: Space.lg),
            ActionButton(
              label: strings.addVehicle,
              onPressed: () =>
                  Router.neglect(context, () => openForm(context, Routes.newVehicle, beneathSheet(widget.state))),
            ),
          ];
        }
        return [
          _Target(
            target,
            // From one vehicle's dashboard there is nothing to change.
            open: chosen == null ? _picking : null,
            onPressed: () => setState(() => _picking = !_picking),
          ),
          const SizedBox(height: Space.md),
          if (_picking && chosen == null)
            for (final vehicle in active)
              VehicleRow(
                vehicle,
                selected: vehicle.id == target.id,
                trailing: vehicle.id == target.id ? SignalIcons.check : null,
                onPressed: () => _pick(vehicle),
              )
          else ...[
            if (_asked case final kind?)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: Notice(strings.captureLater(kind.describe(strings).$1), tone: NoticeTone.information),
              ),
            for (final kind in RecordKind.values)
              if (_applies(kind, target))
                ActionRow(
                  leading: kind.icon,
                  title: kind.describe(strings).$1,
                  subtitle: kind.describe(strings).$2,
                  onPressed: () => setState(() => _asked = kind),
                ),
          ],
        ];
      },
    );
  }
}

/// The vehicle the record will belong to.
class _Target extends StatelessWidget {
  const _Target(this.vehicle, {required this.open, required this.onPressed});
  final Vehicle vehicle;

  /// Whether the list to change it is open, or null when it cannot change.
  final bool? open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final face = Padding(
      padding: const EdgeInsets.fromLTRB(7, 7, Space.md, 7),
      child: Row(
        spacing: Space.md,
        children: [
          VehicleThumbnail(vehicle),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vehicle.name,
                  style: sans(15, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                ),
                Text(VehicleRow.describe(vehicle, strings), style: sans(13, color: signal.muted)),
              ],
            ),
          ),
          if (open case final open?) SignalIcon(open ? SignalIcons.up : SignalIcons.down, color: signal.action),
        ],
      ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: Radii.control,
      side: BorderSide(color: signal.edge),
    );
    if (open == null) {
      return MergeSemantics(
        child: DecoratedBox(
          decoration: ShapeDecoration(color: signal.well, shape: shape),
          child: face,
        ),
      );
    }
    return MergeSemantics(
      child: Semantics(
        expanded: open,
        hint: strings.changeVehicle,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            backgroundColor: WidgetStatePropertyAll(signal.well),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? shape.copyWith(side: BorderSide(color: signal.ink, width: 2))
                  : shape,
            ),
          ),
          child: face,
        ),
      ),
    );
  }
}
