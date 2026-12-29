import 'package:material_ui/material_ui.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../vehicles/presentation/vehicle_art.dart';

/// The vehicle the record will belong to.
class TargetVehicle extends StatelessWidget {
  const TargetVehicle(this.vehicle, {super.key, required this.open, required this.onPressed});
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
