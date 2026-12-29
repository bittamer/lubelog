import 'package:decimal/decimal.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/vehicles.dart';
import 'vehicle_art.dart';
import 'vehicles_state.dart';

/// Everything saved about one vehicle, and what its owner can do with it.
class VehicleProfileScreen extends StatelessWidget {
  const VehicleProfileScreen({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      BackLink(Strings.of(context).vehicles, onPressed: () => context.go(Routes.vehicles)),
      VehicleFinder(
        vehicleId: vehicleId,
        builder: (vehicle) => _Profile(vehicle, key: ValueKey(vehicle.id)),
      ),
    ],
  );
}

class _Profile extends ConsumerStatefulWidget {
  const _Profile(this.vehicle, {super.key});
  final Vehicle vehicle;

  @override
  ConsumerState<_Profile> createState() => _ProfileState();
}

class _ProfileState extends ConsumerState<_Profile> {
  bool _busy = false, _failed = false;

  Future<void> _setArchived(bool archived) async {
    final account = ref.read(accountIdProvider);
    if (_busy || account == null) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await ref.read(garageVehiclesProvider(account).notifier).setArchived(widget.vehicle, archived: archived);
    } on ApiFailure {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final vehicle = widget.vehicle;
    final archivedAt = vehicle.archivedAt;
    final edit = ActionButton(
      label: strings.edit,
      icon: SignalIcons.edit,
      style: archivedAt == null ? ActionStyle.filled : ActionStyle.outlined,
      onPressed: () => openForm(context, Routes.editVehicle(vehicle.id), Routes.vehicle(vehicle.id)),
    );
    final specifications = _specifications(vehicle, strings, formats);
    final ownership = _ownership(vehicle, strings, formats);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VehicleIdentity(vehicle),
        const SizedBox(height: Space.lg),
        if (archivedAt == null)
          edit
        else ...[
          Notice(strings.archivedOn(formats.date(isoDay(archivedAt.toLocal()))), tone: NoticeTone.information),
          const SizedBox(height: Space.lg),
          if (_failed) ...[Notice(strings.changeFailed, tone: NoticeTone.problem), const SizedBox(height: Space.lg)],
          ActionButton(
            label: _busy ? strings.saving : strings.restoreVehicle,
            onPressed: _busy ? null : () => _setArchived(false),
          ),
          const SizedBox(height: 10),
          edit,
        ],
        if (specifications.isNotEmpty) ...[
          SectionTitle(strings.specifications),
          const SizedBox(height: Space.md),
          FactPanel(facts: specifications),
        ],
        if (ownership.isNotEmpty) ...[
          SectionTitle(strings.ownership),
          const SizedBox(height: Space.md),
          FactPanel(facts: ownership),
        ],
        if (vehicle.notes.isNotEmpty) ...[
          SectionTitle(strings.notes),
          const SizedBox(height: Space.xs),
          Text(vehicle.notes, style: sans(15, color: signal.ink)),
        ],
        if (archivedAt == null) ...[
          SectionTitle(strings.archiveVehicle),
          const SizedBox(height: Space.xs),
          Text(strings.archiveHint, style: sans(15, color: signal.muted)),
          const SizedBox(height: Space.md),
          if (_failed) ...[Notice(strings.changeFailed, tone: NoticeTone.problem), const SizedBox(height: Space.md)],
          ActionButton(
            label: _busy ? strings.saving : strings.archiveVehicle,
            icon: SignalIcons.archive,
            style: ActionStyle.outlined,
            onPressed: _busy ? null : () => _setArchived(true),
          ),
        ],
        const SizedBox(height: 26),
        const _PermanentDeletion(),
      ],
    );
  }

  static Map<String, String> _specifications(Vehicle vehicle, Strings strings, Formats formats) => {
    if (vehicle.make.isNotEmpty) strings.make: vehicle.make,
    if (vehicle.model.isNotEmpty) strings.model: vehicle.model,
    if (vehicle.licensePlate.isNotEmpty) strings.licensePlate: vehicle.licensePlate,
    if (vehicle.vin.isNotEmpty) strings.vin: vehicle.vin,
    if (vehicle.fuelTankLitres case final litres?) strings.fuelTank: formats.volume(Decimal.parse(litres)),
    if (vehicle.batteryCapacityKwh case final kwh?) strings.batteryCapacity: formats.energy(Decimal.parse(kwh)),
  };

  static Map<String, String> _ownership(Vehicle vehicle, Strings strings, Formats formats) => {
    if (vehicle.purchasedAt case final day?) strings.purchaseDate: formats.date(day),
    if (vehicle.purchasePrice case final price?)
      strings.purchasePrice: formats.money(Decimal.parse(price), vehicle.purchaseCurrency),
    if (vehicle.purchaseOdometerKm case final km?) strings.purchaseOdometer: formats.distance(Decimal.fromInt(km)),
    if (vehicle.soldAt case final day?) strings.saleDate: formats.date(day),
    if (vehicle.salePrice case final price?)
      strings.salePrice: formats.money(Decimal.parse(price), vehicle.saleCurrency),
    if (vehicle.saleOdometerKm case final km?) strings.saleOdometer: formats.distance(Decimal.fromInt(km)),
  };
}

/// Explains why there is no delete button. Issue #7 brings the recent sign-in check it has to wait
/// for, and the server refuses until then.
class _PermanentDeletion extends StatelessWidget {
  const _PermanentDeletion();

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.md,
          children: [
            SignalIcon(SignalIcons.lock, color: signal.muted),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      strings.permanentDeletion,
                      style: sans(15, weight: FontWeight.w600, color: signal.ink),
                    ),
                  ),
                  Text(strings.permanentDeletionHelp, style: sans(15, color: signal.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
