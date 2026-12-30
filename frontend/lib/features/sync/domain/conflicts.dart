import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/sync/sync_engine.dart';
import '../../attachments/domain/attachments.dart';
import '../../capture/domain/charging.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/corrections.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicles.dart';

/// Fields that caused the server to turn down a record or file.
enum AffectedField {
  vehicle,
  currency,
  amount,
  reading,
  dateTime,
  fuel,
  charging,
  maintenance,
  expense,
  notes,
  relatedRecord,
  submissionId,
  access,
  session,
  fileSize,
  fileType,
  storedFile,
  fileId,
  recordDetails,
}

/// Local views and calculations that include an unconfirmed item until it is resolved.
enum ProvisionalEffect {
  localHistory,
  spending,
  fuelEfficiency,
  chargingEfficiency,
  vehicleDistance,
  waitingFiles,
  localFileOnly,
  separateEdit,
}

/// Two independently entered records (different client IDs) that look like the same event.
class LikelyDuplicate {
  const LikelyDuplicate({
    required this.first,
    required this.second,
    required this.timeGap,
    required this.sameCost,
    required this.sameReading,
  });

  final LocalRecord first;
  final LocalRecord second;
  final Duration timeGap;
  final bool sameCost;
  final bool sameReading;

  String get key {
    final a = first.clientId, b = second.clientId;
    return a.compareTo(b) <= 0 ? '$a:$b' : '$b:$a';
  }
}

/// A saved correction proposal whose server record changed or disappeared.
class StaleEdit {
  const StaleEdit({required this.proposal, required this.current});

  final LocalRecord proposal;
  final LocalRecord? current;
}

/// Everything waiting for the owner on Needs attention.
class AttentionSummary {
  const AttentionSummary({
    this.refusedRecords = const [],
    this.unreadable = const [],
    this.refusedFiles = const [],
    this.staleEdits = const [],
    this.duplicates = const [],
  });

  final List<LocalRecord> refusedRecords;

  /// Unsent entries of another version of the app. They can only be exported or discarded.
  final List<LocalRecord> unreadable;
  final List<LocalAttachment> refusedFiles;
  final List<StaleEdit> staleEdits;
  final List<LikelyDuplicate> duplicates;

  int get refusedCount => refusedRecords.length + unreadable.length + refusedFiles.length;
  int get total => refusedCount + staleEdits.length + duplicates.length;
  bool get isEmpty => total == 0;
}

/// Windows used when comparing independently entered records on the same vehicle and type.
const duplicateCloseWindow = Duration(minutes: 30);
const duplicateSameDayWindow = Duration(hours: 24);

/// Compare vehicle, type, time, cost and reading across records in the same garage.
/// Replay of the same client ID produces one row and never appears here.
List<LikelyDuplicate> findLikelyDuplicates(List<LocalRecord> records, {Set<(String, String)> kept = const {}}) {
  final pairs = <LikelyDuplicate>[];
  for (var i = 0; i < records.length; i++) {
    final a = records[i];
    for (var j = i + 1; j < records.length; j++) {
      final b = records[j];
      if (a.garageId != b.garageId || a.clientId == b.clientId) continue;
      if (a.vehicleId != b.vehicleId || a.recordType != b.recordType) continue;
      final ordered = a.clientId.compareTo(b.clientId) <= 0 ? (a.clientId, b.clientId) : (b.clientId, a.clientId);
      if (kept.contains(ordered)) continue;

      final match = _comparePair(a, b);
      if (match != null) pairs.add(match);
    }
  }
  pairs.sort((a, b) {
    final time = b.first.occurredAt.compareTo(a.first.occurredAt);
    if (time != 0) return time;
    return a.key.compareTo(b.key);
  });
  return pairs;
}

LikelyDuplicate? _comparePair(LocalRecord a, LocalRecord b) {
  final gap = a.occurredAt.difference(b.occurredAt).abs();
  if (gap > duplicateSameDayWindow) return null;

  final costA = a.totalAmount == null ? null : Decimal.parse(a.totalAmount!);
  final costB = b.totalAmount == null ? null : Decimal.parse(b.totalAmount!);
  final hasBothCosts = costA != null && costB != null;
  final sameCost = hasBothCosts && costA == costB && a.currency == b.currency;
  final costDiffers = hasBothCosts && !sameCost;
  if (costDiffers) return null;

  final kmA = a.odometerKm == null ? null : Decimal.parse(a.odometerKm!);
  final kmB = b.odometerKm == null ? null : Decimal.parse(b.odometerKm!);
  final hasBothReadings = kmA != null && kmB != null;
  final sameReading = hasBothReadings && kmA == kmB;
  final readingDiffers = hasBothReadings && !sameReading;
  if (readingDiffers) return null;

  var likely = false;
  if (sameCost && sameReading) {
    likely = true;
  } else if (gap <= duplicateCloseWindow) {
    if (sameCost || sameReading) {
      likely = true;
    } else {
      likely = _sameWithoutCostOrReading(a, b);
    }
  }
  if (!likely) return null;

  final firstFirst =
      a.occurredAt.isAfter(b.occurredAt) ||
      (a.occurredAt == b.occurredAt &&
          (a.createdLocalAt.isAfter(b.createdLocalAt) ||
              (a.createdLocalAt == b.createdLocalAt && a.clientId.compareTo(b.clientId) < 0)));
  return LikelyDuplicate(
    first: firstFirst ? a : b,
    second: firstFirst ? b : a,
    timeGap: gap,
    sameCost: sameCost,
    sameReading: sameReading,
  );
}

bool _sameWithoutCostOrReading(LocalRecord a, LocalRecord b) => switch (RecordType.fromJson(a.recordType)) {
  RecordType.fuel => _sameFuelVolume(a.fuel, b.fuel),
  RecordType.charging => _sameChargingEnergy(a.session, b.session),
  RecordType.maintenance => _sameText(a.description, b.description),
  RecordType.note => _sameText(a.notes, b.notes),
  RecordType.reading || RecordType.expense => false,
};

bool _sameFuelVolume(Fuel? a, Fuel? b) {
  if (a?.volume == null || b?.volume == null || a!.unit != b!.unit) return false;
  return Decimal.parse(a.volume!) == Decimal.parse(b.volume!);
}

bool _sameChargingEnergy(Charging? a, Charging? b) {
  final left = a?.energyKwh, right = b?.energyKwh;
  if (left == null || right == null) return false;
  return Decimal.parse(left) == Decimal.parse(right);
}

bool _sameText(String a, String b) {
  final left = a.trim().toLowerCase(), right = b.trim().toLowerCase();
  return left.isNotEmpty && left == right;
}

/// Active vehicles in this garage that can accept [record] if the account can write.
List<Vehicle> compatibleActiveVehicles(LocalRecord record, List<Vehicle> active, GarageRole? role) {
  if (role == null || role == GarageRole.viewer) return const [];
  final type = RecordType.fromJson(record.recordType);
  return [
    for (final vehicle in active)
      if (vehicle.id != record.vehicleId &&
          (type != RecordType.fuel || vehicle.powertrain.takesFuel) &&
          (type != RecordType.charging || vehicle.powertrain.plugsIn))
        vehicle,
  ];
}

/// Active vehicles in this garage that can accept a standalone refused vehicle document.
List<Vehicle> reassignableVehiclesForFile(LocalAttachment file, List<Vehicle> active, GarageRole? role) {
  if (role == null || role == GarageRole.viewer || file.recordClientId != null) return const [];
  return [
    for (final vehicle in active)
      if (vehicle.id != file.vehicleId) vehicle,
  ];
}

/// Affected fields for a refused record, derived from server field errors and error code.
List<AffectedField> affectedFieldsForRecord(LocalRecord record) {
  final out = <AffectedField>{};
  for (final field in record.errorFields) {
    final root = field.split('.').first;
    switch (root) {
      case 'vehicle_id':
        out.add(AffectedField.vehicle);
      case 'currency':
        out.add(AffectedField.currency);
        if (record.totalAmount != null) out.add(AffectedField.amount);
      case 'total_amount':
        out.add(AffectedField.amount);
      case 'reading' || 'entered_value' || 'entered_unit' || 'meter_change' || 'meter_end_value':
        out.add(AffectedField.reading);
      case 'occurred_at':
        out.add(AffectedField.dateTime);
      case 'fuel':
        out.add(AffectedField.fuel);
      case 'charging':
        out.add(AffectedField.charging);
      case 'maintenance' || 'description' || 'items':
        out.add(AffectedField.maintenance);
      case 'expense':
        out.add(AffectedField.expense);
      case 'related_id':
        out.add(AffectedField.relatedRecord);
      case 'note' || 'notes':
        if (field.contains('related_id')) {
          out.add(AffectedField.relatedRecord);
        } else {
          out.add(AffectedField.notes);
        }
    }
  }
  switch (record.lastError) {
    case 'vehicle_archived' || ApiFailure.notFound:
      out.add(AffectedField.vehicle);
    case 'currency_mismatch':
      out
        ..add(AffectedField.currency)
        ..add(AffectedField.amount);
    case 'conflict':
      out.add(AffectedField.submissionId);
    case ApiFailure.permissionDenied:
      out.add(AffectedField.access);
    case ApiFailure.notAuthenticated:
      out.add(AffectedField.session);
  }
  if (out.isEmpty) out.add(AffectedField.recordDetails);
  return out.toList();
}

/// Affected fields for a refused attachment.
List<AffectedField> affectedFieldsForFile(LocalAttachment file) => switch (file.lastError) {
  'vehicle_archived' || ApiFailure.notFound => const [AffectedField.vehicle],
  ApiFailure.permissionDenied => const [AffectedField.access],
  ApiFailure.notAuthenticated => const [AffectedField.session],
  ApiFailure.fileTooLarge => const [AffectedField.fileSize],
  'unsupported_file' => const [AffectedField.fileType],
  SyncEngine.fileMissing => const [AffectedField.storedFile],
  'conflict' => const [AffectedField.fileId],
  _ => const [AffectedField.storedFile],
};

/// Local calculations and views that provisionally reflect [record].
List<ProvisionalEffect> provisionalEffectsForRecord(LocalRecord record, {required int waitingFiles}) => [
  ProvisionalEffect.localHistory,
  if (record.totalAmount != null) ProvisionalEffect.spending,
  if (record.fuelJson != null) ProvisionalEffect.fuelEfficiency,
  if (record.chargingJson != null) ProvisionalEffect.chargingEfficiency,
  if (record.enteredValue != null) ProvisionalEffect.vehicleDistance,
  if (waitingFiles > 0) ProvisionalEffect.waitingFiles,
];

/// Whether reassignment to another authorized vehicle makes sense for this refusal.
bool recordCanReassign(LocalRecord record, List<Vehicle> compatible) {
  if (compatible.isEmpty) return false;
  return switch (record.lastError) {
    'vehicle_archived' || ApiFailure.notFound => true,
    'invalid' => record.errorFields.contains('vehicle_id'),
    _ => false,
  };
}

/// Whether opening the edit form makes sense for this refusal.
bool recordCanCorrect(LocalRecord record, GarageRole? role, List<Vehicle> active, List<Vehicle> allVehicles) {
  if (role == null || role == GarageRole.viewer) return false;
  if (record.lastError == ApiFailure.permissionDenied || record.lastError == ApiFailure.notAuthenticated) return false;
  final hasVehicle = allVehicles.any((v) => v.id == record.vehicleId);
  final hasActiveTarget =
      active.any((v) => v.id == record.vehicleId) || compatibleActiveVehicles(record, active, role).isNotEmpty;
  if (!hasVehicle && !hasActiveTarget) return false;
  return switch (record.lastError) {
    'invalid' || 'currency_mismatch' || 'conflict' => true,
    'vehicle_archived' || ApiFailure.notFound => hasActiveTarget,
    _ => true,
  };
}

/// Whether signing in again or checking authentication is applicable.
bool refusalNeedsLogin(String? code) => code == ApiFailure.permissionDenied || code == ApiFailure.notAuthenticated;

/// Pairs the signed-in owner explicitly marked "Keep both" on this device.
final keptPairsProvider = StreamProvider.autoDispose<Set<(String, String)>>((ref) {
  final account = ref.watch(accountIdProvider);
  if (account == null) return const Stream.empty();
  final garage = ref.watch(personalGarageProvider(account).select((g) => g.value?.id));
  if (garage == null) return const Stream.empty();
  return ref.watch(localStoreProvider(account)).watchKeptPairs(garage);
});

/// Live summary of everything that needs owner review on this device.
final attentionProvider = Provider.autoDispose<AttentionSummary>((ref) {
  final records = ref.watch(timelineProvider).value ?? const <LocalRecord>[];
  final attachments = ref.watch(attachmentsProvider).value ?? const <LocalAttachment>[];
  final corrections = ref.watch(storedCorrectionsProvider).value ?? const <String, LocalRecord>{};
  final kept = ref.watch(keptPairsProvider).value ?? const <(String, String)>{};

  final refusedRecords = [
    for (final record in records)
      if (record.syncStatus == SyncStatus.failed) record,
  ];
  final unreadable = ref.watch(unreadableProvider).value ?? const <LocalRecord>[];
  final refusedRecordIds = {for (final r in refusedRecords.followedBy(unreadable)) r.clientId};
  final refusedFiles = [
    for (final file in attachments)
      if (file.syncStatus == SyncStatus.failed && !refusedRecordIds.contains(file.recordClientId)) file,
  ];
  final byId = {for (final r in records) r.clientId: r};
  final staleEdits = [
    for (final proposal in corrections.values) StaleEdit(proposal: proposal, current: byId[proposal.clientId]),
  ];
  final duplicates = findLikelyDuplicates(records, kept: kept);
  return AttentionSummary(
    refusedRecords: refusedRecords,
    unreadable: unreadable,
    refusedFiles: refusedFiles,
    staleEdits: staleEdits,
    duplicates: duplicates,
  );
});
