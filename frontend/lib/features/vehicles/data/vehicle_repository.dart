import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';

final vehicleRepositoryProvider = Provider((ref) => VehicleRepository(ref.watch(apiProvider)));

/// Vehicle calls. Every failure is an [ApiFailure].
class VehicleRepository {
  const VehicleRepository(this._api);
  final OdometrixApi _api;

  /// Active and archived vehicles, oldest first.
  Future<List<Vehicle>> all(String garageId) => ApiFailure.guard(
    () async => (await _api.vehicles.listVehicles(garageId: garageId, includeArchived: true)).vehicles,
  );

  /// Sending the same [submissionId] again returns the vehicle it already added.
  Future<Vehicle> create(String garageId, String submissionId, Map<String, Object?> details) => ApiFailure.guard(
    () => _api.vehicles.createVehicle(
      garageId: garageId,
      body: NewVehicleRequest.fromJson({...details, 'submission_id': submissionId}),
    ),
  );

  /// Null clears a field. Fields that are not mentioned stay as they are.
  Future<Vehicle> update(Vehicle vehicle, Map<String, Object?> changes) => ApiFailure.guard(
    () => _api.vehicles.updateVehicle(garageId: vehicle.garageId, vehicleId: vehicle.id, body: _Changes(changes)),
  );

  Future<Vehicle> setArchived(Vehicle vehicle, {required bool archived}) => ApiFailure.guard(
    () => archived
        ? _api.vehicles.archiveVehicle(garageId: vehicle.garageId, vehicleId: vehicle.id)
        : _api.vehicles.unarchiveVehicle(garageId: vehicle.garageId, vehicleId: vehicle.id),
  );

  /// For good. The server may ask for recent proof first, and then deletes nothing.
  Future<void> delete(Vehicle vehicle) =>
      ApiFailure.guard(() => _api.vehicles.deleteVehicle(garageId: vehicle.garageId, vehicleId: vehicle.id));

  Future<Uint8List> photo(String garageId, String vehicleId, {GetVehiclePhotoSize size = GetVehiclePhotoSize.full}) =>
      ApiFailure.guard(
        () async => Uint8List.fromList(
          await _api.vehicles.getVehiclePhoto(garageId: garageId, vehicleId: vehicleId, size: size),
        ),
      );

  Future<Vehicle> replacePhoto(Vehicle vehicle, Uint8List bytes) => ApiFailure.guard(
    () => _api.vehicles.replaceVehiclePhoto(
      garageId: vehicle.garageId,
      vehicleId: vehicle.id,
      photo: MultipartFile.fromBytes(bytes, filename: 'photo'),
      // Browsers count the whole upload against this, and phones are often on a slow connection.
      options: Options(receiveTimeout: const Duration(minutes: 3)),
    ),
  );

  Future<Vehicle> removePhoto(Vehicle vehicle) =>
      ApiFailure.guard(() => _api.vehicles.removeVehiclePhoto(garageId: vehicle.garageId, vehicleId: vehicle.id));
}

/// The generated request leaves null out, which would make clearing a field impossible.
class _Changes extends PatchedVehicleDetailsRequest {
  const _Changes(this._values);
  final Map<String, Object?> _values;

  @override
  Map<String, Object?> toJson() => _values;
}
