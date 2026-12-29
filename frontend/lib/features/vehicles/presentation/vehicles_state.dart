import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../domain/vehicles.dart';

/// Says that the vehicles are still loading or could not be loaded, and offers another try.
class VehiclesNotReady extends ConsumerWidget {
  const VehiclesNotReady({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    if (ref.watch(vehicleListProvider).isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xl),
        child: Text(
          strings.openingVehicles,
          textAlign: TextAlign.center,
          style: sans(15, color: Signal.of(context).muted),
        ),
      );
    }
    // The app opened from this device's copies, and the garage is not among them. Never call it empty.
    final notHere = switch (ref.watch(authControllerProvider)) {
      SignedIn(:final confirmed) => !confirmed,
      _ => false,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.md),
        Notice(notHere ? strings.vehiclesNotHere : strings.vehiclesUnreachable, tone: NoticeTone.problem),
        const SizedBox(height: Space.md),
        ActionButton(
          label: strings.tryAgain,
          style: ActionStyle.outlined,
          onPressed: () {
            final account = ref.read(accountIdProvider);
            if (account == null) return;
            ref
              ..invalidate(personalGarageProvider(account))
              ..invalidate(garageVehiclesProvider(account));
          },
        ),
      ],
    );
  }
}

/// Finds the vehicle an address names, and says so when there is none.
class VehicleFinder extends ConsumerWidget {
  const VehicleFinder({super.key, required this.vehicleId, required this.builder});
  final String vehicleId;
  final Widget Function(Vehicle vehicle) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicles = ref.watch(vehicleListProvider).value;
    if (vehicles == null) return const VehiclesNotReady();
    final vehicle = vehicles.where((vehicle) => vehicle.id == vehicleId).firstOrNull;
    if (vehicle != null) return builder(vehicle);
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Notice(Strings.of(context).vehicleGone, tone: NoticeTone.information),
    );
  }
}
