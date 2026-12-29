import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/storage/attachment_store.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../auth/presentation/confirm_identity.dart';
import '../../sync/domain/sync_controller.dart';
import '../domain/vehicles.dart';
import 'vehicles_state.dart';

/// Asks before a vehicle is deleted for good, by name. If the server then wants recent proof, the
/// same sheet asks for that. Every other way out leaves the vehicle as it is.
class DeleteVehicleSheet extends ConsumerStatefulWidget {
  const DeleteVehicleSheet({super.key, required this.state, required this.vehicleId});
  final GoRouterState state;
  final String vehicleId;

  @override
  ConsumerState<DeleteVehicleSheet> createState() => _DeleteVehicleSheetState();
}

class _DeleteVehicleSheetState extends ConsumerState<DeleteVehicleSheet> {
  bool _busy = false, _failed = false, _needsProof = false;

  Future<void> _delete(Vehicle vehicle) async {
    final account = ref.read(accountIdProvider);
    if (_busy || account == null) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final files = ref.read(attachmentStoreProvider(account));
    final sync = ref.read(syncProvider(account).notifier);
    try {
      await ref.read(garageVehiclesProvider(account).notifier).delete(vehicle);
      try {
        await files.dropVehicle(vehicle.id);
      } on Object {
        // The server names them as removed at the next sync.
      }
      unawaited(sync.sync(pull: false));
      // The sheet and the profile under it have nothing left to show.
      if (mounted) Router.neglect(context, () => context.go(Routes.vehicles));
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _needsProof = failure.code == ApiFailure.reauthenticationRequired;
        _failed = !_needsProof;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = ref.watch(vehicleListProvider).value;
    final vehicle = vehicles?.where((vehicle) => vehicle.id == widget.vehicleId).firstOrNull;
    final auth = ref.watch(authControllerProvider);
    final muted = sans(15, color: Signal.of(context).muted);
    return SheetFrame(
      state: widget.state,
      title: (strings) => vehicle == null ? strings.permanentDeletion : strings.deleteTitle(vehicle.name),
      builder: (context, strings, close) {
        if (vehicle == null) {
          return [VehicleFinder(vehicleId: widget.vehicleId, builder: (_) => const SizedBox.shrink())];
        }
        final returned = auth is SignedIn && !_busy && !_failed
            ? confirmationNotice(strings, auth.options, widget.state.uri.queryParameters['identity'])
            : null;
        final notice = _failed ? (strings.deleteUnconfirmed(vehicle.name), NoticeTone.problem) : returned;
        return [
          if (_needsProof)
            ConfirmIdentity(
              returnTo: widget.state.uri.path,
              label: strings.deleteVehicle(vehicle.name),
              busyLabel: strings.deleting,
              style: ActionStyle.danger,
              onConfirmed: () => _delete(vehicle),
            )
          else ...[
            Text(strings.deleteWarning(vehicle.name), style: muted),
            if (notice case (final text, final tone)) ...[const SizedBox(height: Space.md), Notice(text, tone: tone)],
            const SizedBox(height: Space.md),
            ActionButton(
              label: _busy ? strings.deleting : strings.deleteVehicle(vehicle.name),
              style: ActionStyle.danger,
              onPressed: _busy ? null : () => _delete(vehicle),
            ),
          ],
          const SizedBox(height: Space.md),
          ActionButton(label: strings.keepVehicle(vehicle.name), style: ActionStyle.outlined, onPressed: close),
        ];
      },
    );
  }
}
