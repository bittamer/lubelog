import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';

/// What the selector needs to know about a vehicle.
class VehicleSummary {
  const VehicleSummary({required this.id, required this.name});
  final String id, name;
}

/// The vehicles in the garage. Always empty until issue #10 adds them.
final vehiclesProvider = Provider<List<VehicleSummary>>((ref) => const []);

/// The id picked in the selector, or null for All vehicles. It lasts until the app is reopened or
/// somebody else signs in.
final vehicleChoiceProvider = NotifierProvider<VehicleChoice, String?>(VehicleChoice.new);

class VehicleChoice extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(authControllerProvider.select((auth) => auth is SignedIn ? auth.user.id : null));
    return null;
  }

  void choose(String? id) => state = id;
}

/// The chosen vehicle, or null for All vehicles. A vehicle that has left the garage counts as All.
final chosenVehicleProvider = Provider<VehicleSummary?>((ref) {
  final id = ref.watch(vehicleChoiceProvider);
  return ref.watch(vehiclesProvider).where((vehicle) => vehicle.id == id).firstOrNull;
});
