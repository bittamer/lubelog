import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_failure.dart';
import '../api/generated/odometrix_api.dart';
import '../api/transport.dart';
import '../storage/local_database.dart';

final attachmentApiProvider = Provider((ref) => AttachmentApi(ref.watch(apiProvider)));

/// Attachment calls. Every failure is an [ApiFailure].
class AttachmentApi {
  const AttachmentApi(this._api);
  final OdometrixApi _api;

  // Browsers count the whole transfer against this, and phones are often on a slow connection.
  static Options get _patient => Options(receiveTimeout: const Duration(minutes: 3));

  Future<AttachmentList> all(String garageId) =>
      ApiFailure.guard(() => _api.attachments.listAttachments(garageId: garageId));

  /// Send a file. The answer is the same for the first time and for a repeat. Anything but a
  /// complete answer about this very file counts as none.
  Future<Attachment> send(LocalAttachment attachment, Uint8List bytes) => ApiFailure.guard(() async {
    try {
      final answer = await _api.attachments.uploadAttachment(
        garageId: attachment.garageId,
        clientId: attachment.clientId,
        vehicleId: attachment.vehicleId,
        recordClientId: attachment.recordClientId,
        file: MultipartFile.fromBytes(bytes, filename: attachment.name),
        options: _patient,
      );
      if (answer.clientId != attachment.clientId) throw const ApiFailure(ApiFailure.unreachable);
      return answer;
    } on DioException catch (error) {
      // A proxy in front of Odometrix may have a limit of its own, and says so in its own words.
      if (error.response?.statusCode == 413) throw const ApiFailure(ApiFailure.fileTooLarge);
      rethrow;
    }
  });

  Future<Uint8List> content(LocalAttachment attachment) => ApiFailure.guard(() async {
    final bytes = Uint8List.fromList(
      await _api.attachments.getAttachmentContent(
        garageId: attachment.garageId,
        clientId: attachment.clientId,
        options: _patient,
      ),
    );
    if (bytes.isEmpty) throw const ApiFailure(ApiFailure.unreachable);
    return bytes;
  });

  /// For good. Works before an upload arrived too, which then can no longer add it.
  Future<void> remove(LocalAttachment attachment) => ApiFailure.guard(
    () => _api.attachments.removeAttachment(garageId: attachment.garageId, clientId: attachment.clientId),
  );
}
