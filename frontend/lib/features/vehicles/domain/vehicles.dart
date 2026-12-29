import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/storage/local_store.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../garage/data/garage_repository.dart';
import '../data/vehicle_repository.dart';

final accountIdProvider = Provider<String?>(
  (ref) => ref.watch(authControllerProvider.select((auth) => auth is SignedIn ? auth.user.id : null)),
);

/// Every vehicle in the personal garage, archived ones too. Keyed by account like the garage, so
/// that signing in as someone else can never show the previous person's vehicles. Starts with this
/// device's copy, as the garage does.
final garageVehiclesProvider = AsyncNotifierProvider.autoDispose.family<GarageVehicles, List<Vehicle>, String>(
  GarageVehicles.new,
);

class GarageVehicles extends AsyncNotifier<List<Vehicle>> {
  GarageVehicles(this._accountId);
  final String _accountId;
  int _changes = 0;

  VehicleRepository get _repository => ref.read(vehicleRepositoryProvider);
  LocalStore get _store => ref.read(localStoreProvider(_accountId));

  @override
  Future<List<Vehicle>> build() async {
    final garageId = await ref.watch(personalGarageProvider(_accountId).selectAsync((garage) => garage.id));
    if (await _store.vehicles(garageId) case final kept?) return kept;
    final vehicles = await _repository.all(garageId);
    if (ref.mounted) _keepCopy(garageId, vehicles);
    return vehicles;
  }

  /// Pick up changes from another device, keeping what is on the screen until they arrive. Throws
  /// [ApiFailure] without an answer, and then changes nothing.
  Future<void> refresh() async {
    final garageId = (await ref.read(personalGarageProvider(_accountId).future)).id;
    if (!ref.mounted) return;
    final before = _changes;
    final vehicles = await _repository.all(garageId);
    // An answer from before a change made here would undo it on the screen.
    if (ref.mounted && before == _changes) _show(garageId, vehicles);
  }

  void _show(String garageId, List<Vehicle> vehicles) {
    state = AsyncData(vehicles);
    _keepCopy(garageId, vehicles);
  }

  void _keepCopy(String garageId, List<Vehicle> vehicles) {
    if (ref.read(keepsCopiesProvider)) unawaited(_store.keepVehicles(garageId, vehicles));
  }

  Future<Vehicle> create(String submissionId, Map<String, Object?> details) async {
    final garage = await ref.read(personalGarageProvider(_accountId).future);
    return _keep(await _repository.create(garage.id, submissionId, details));
  }

  Future<Vehicle> edit(Vehicle vehicle, Map<String, Object?> changes) async =>
      _keep(await _repository.update(vehicle, changes));

  Future<Vehicle> setArchived(Vehicle vehicle, {required bool archived}) async =>
      _keep(await _repository.setArchived(vehicle, archived: archived));

  Future<Vehicle> replacePhoto(Vehicle vehicle, Uint8List bytes) async =>
      _keep(await _repository.replacePhoto(vehicle, bytes));

  Future<Vehicle> removePhoto(Vehicle vehicle) async => _keep(await _repository.removePhoto(vehicle));

  Future<void> delete(Vehicle vehicle) async {
    try {
      await _repository.delete(vehicle);
    } on ApiFailure catch (failure) {
      // Already gone, as after a first try whose answer was lost.
      if (failure.code != ApiFailure.notFound) rethrow;
    }
    if (!ref.mounted) return;
    _changes++;
    _show(vehicle.garageId, [...?state.value?.where((other) => other.id != vehicle.id)]);
    unawaited(_store.forgetVehicle(vehicle.id));
  }

  Vehicle _keep(Vehicle vehicle) {
    if (!ref.mounted) return vehicle;
    _changes++;
    final vehicles = [...?state.value];
    if (!state.hasValue) {
      // The others are not here yet, and this one alone would pass for the whole garage.
      ref.invalidateSelf();
      return vehicle;
    }
    final at = vehicles.indexWhere((other) => other.id == vehicle.id);
    at < 0 ? vehicles.add(vehicle) : vehicles[at] = vehicle;
    _show(vehicle.garageId, vehicles);
    return vehicle;
  }
}

/// The signed-in account's vehicles, or why they are not here yet.
final vehicleListProvider = Provider.autoDispose<AsyncValue<List<Vehicle>>>((ref) {
  final account = ref.watch(accountIdProvider);
  return account == null ? const AsyncLoading() : ref.watch(garageVehiclesProvider(account));
});

/// Vehicles in active use. Empty while they load, so check [vehicleListProvider] before saying
/// that there are none.
final vehiclesProvider = Provider.autoDispose<List<Vehicle>>(
  (ref) => [...?ref.watch(vehicleListProvider).value?.where((vehicle) => vehicle.archivedAt == null)],
);

final archivedVehiclesProvider = Provider.autoDispose<List<Vehicle>>(
  (ref) => [...?ref.watch(vehicleListProvider).value?.where((vehicle) => vehicle.archivedAt != null)],
);

/// A photo, loaded with the session cookie. The version makes a replaced photo load again.
typedef PhotoKey = ({String garageId, String vehicleId, String version});
final vehiclePhotoProvider = FutureProvider.autoDispose.family<Uint8List, PhotoKey>(
  (ref, key) => ref.watch(vehicleRepositoryProvider).photo(key.garageId, key.vehicleId),
);

/// The small copy of a photo for lists, which also stands in for the photo itself without the server.
final vehicleThumbnailProvider = FutureProvider.autoDispose.family<Uint8List, PhotoKey>((ref, key) {
  final account = ref.watch(accountIdProvider);
  final thumbnails = account == null ? null : ref.watch(thumbnailsProvider(account));
  return thumbnails?.load(key) ?? Future.error(const ApiFailure(ApiFailure.notAuthenticated));
});

final thumbnailsProvider = Provider.autoDispose.family<Thumbnails, String>(
  (ref, accountId) => Thumbnails(
    ref.watch(localStoreProvider(accountId)),
    ref.watch(vehicleRepositoryProvider),
    keep: ref.watch(keepsCopiesProvider),
  ),
);

class Thumbnails {
  const Thumbnails(this._store, this._repository, {required this.keep});
  final LocalStore _store;
  final VehicleRepository _repository;
  final bool keep;

  /// From this device, or from the server and then kept here.
  Future<Uint8List> load(PhotoKey key) async {
    if (await _store.photo(key.vehicleId, key.version) case final kept?) return kept;
    final photo = await _repository.photo(key.garageId, key.vehicleId, size: GetVehiclePhotoSize.thumbnail);
    if (keep) await _store.keepPhoto(key.vehicleId, key.version, photo);
    return photo;
  }

  /// Keep every active vehicle's here before anybody looks at them. One that fails is tried again
  /// after the next sync.
  Future<void> loadAll(List<Vehicle> vehicles) async {
    if (!keep) return;
    for (final vehicle in vehicles) {
      final version = vehicle.photoVersion;
      if (version == null || vehicle.archivedAt != null) continue;
      try {
        await load((garageId: vehicle.garageId, vehicleId: vehicle.id, version: version));
      } on ApiFailure catch (failure) {
        if (failure.code == ApiFailure.unreachable) return;
      }
    }
  }
}

extension PowertrainEnergy on Powertrain {
  bool get takesFuel => this != Powertrain.batteryElectric;
  bool get plugsIn => this == Powertrain.batteryElectric || this == Powertrain.plugInHybrid;
}
