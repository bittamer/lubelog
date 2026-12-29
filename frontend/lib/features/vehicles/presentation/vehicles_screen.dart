import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/vehicles.dart';
import 'vehicle_art.dart';
import 'vehicles_state.dart';

/// Every vehicle in the garage, archived ones apart from the rest.
class VehiclesScreen extends ConsumerWidget {
  const VehiclesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final active = ref.watch(vehiclesProvider), archived = ref.watch(archivedVehiclesProvider);
    Widget row(Vehicle vehicle) =>
        VehicleRow(vehicle, trailing: SignalIcons.right, onPressed: () => context.go(Routes.vehicle(vehicle.id)));
    return PageBody(
      children: [
        PageTitle(strings.vehicles),
        const SizedBox(height: Space.md),
        if (!ref.watch(vehicleListProvider).hasValue)
          const VehiclesNotReady()
        else ...[
          if (active.isEmpty)
            Text(
              archived.isEmpty ? strings.noVehicles : strings.noActiveVehicles,
              style: sans(15, color: signal.muted),
            ),
          for (final vehicle in active) row(vehicle),
          const SizedBox(height: Space.lg),
          ActionButton(
            label: strings.addVehicle,
            onPressed: () => openForm(context, Routes.newVehicle, Routes.vehicles),
          ),
          if (archived.isNotEmpty) ...[
            SectionTitle(strings.archived),
            const SizedBox(height: Space.sm),
            for (final vehicle in archived) row(vehicle),
          ],
        ],
      ],
    );
  }
}
