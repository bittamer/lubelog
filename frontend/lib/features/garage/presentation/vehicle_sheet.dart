import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/sheet.dart';
import '../domain/vehicle_choice.dart';

/// Chooses one vehicle or all of them. The page underneath stays the same.
class VehicleSheet extends ConsumerWidget {
  const VehicleSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicles = ref.watch(vehiclesProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    return SheetFrame(
      state: state,
      title: (strings) => strings.chooseVehicle,
      builder: (context, strings, close) {
        Widget row(VehicleSummary? vehicle, String title, String? subtitle) => ActionRow(
          leading: vehicle == null ? SignalIcons.garage : null,
          title: title,
          subtitle: subtitle,
          selected: vehicle?.id == chosen?.id,
          trailing: vehicle?.id == chosen?.id ? SignalIcons.check : null,
          onPressed: () {
            ref.read(vehicleChoiceProvider.notifier).choose(vehicle?.id);
            close();
          },
        );
        return [
          row(null, strings.allVehicles, vehicles.isEmpty ? strings.noVehicles : null),
          for (final vehicle in vehicles) row(vehicle, vehicle.name, null),
        ];
      },
    );
  }
}
