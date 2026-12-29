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
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import 'target_vehicle.dart';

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

/// The kinds of record. Fuel and odometer forms are available. The others arrive with issues #18 to
/// #21, and until then say they cannot be logged instead of pretending to save.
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

  void _open(RecordKind kind, Vehicle target) {
    if (kind != RecordKind.odometer && kind != RecordKind.fuel) return setState(() => _asked = kind);
    // A previous confirmation would cover Save on the next form.
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    // The form starts with the vehicle this sheet shows, and takes its place in the history.
    rememberVehicle(ref.read(accountIdProvider), target.id);
    final beneath = beneathSheet(widget.state);
    final path = kind == RecordKind.fuel ? Routes.fuel(beneath) : Routes.reading(beneath);
    Router.neglect(
      context,
      // Without the page underneath in the history, Back must not be trusted to reach it.
      () => openedInApp(widget.state) ? openForm(context, path, beneath) : context.go(path),
    );
  }

  static bool _applies(RecordKind kind, Vehicle vehicle) => switch (kind) {
    RecordKind.fuel => vehicle.powertrain.takesFuel,
    RecordKind.charging => vehicle.powertrain.plugsIn,
    _ => true,
  };

  void _pick(Vehicle vehicle) {
    rememberVehicle(ref.read(accountIdProvider), vehicle.id);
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
    final target =
        chosen ??
        active.where((vehicle) => vehicle.id == _picked).firstOrNull ??
        lastUsedVehicle(ref.watch(accountIdProvider), active, logged: ref.watch(lastLoggedProvider).value);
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
          TargetVehicle(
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
                  onPressed: () => _open(kind, target),
                ),
          ],
        ];
      },
    );
  }
}
