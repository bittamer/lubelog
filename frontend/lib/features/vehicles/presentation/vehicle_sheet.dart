import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/destination.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../care/domain/cue.dart';
import '../../care/presentation/care_cue.dart';
import '../domain/vehicle_choice.dart';
import '../domain/vehicles.dart';
import 'vehicle_art.dart';

/// Chooses one vehicle or all of them. The destination underneath stays the same.
class VehicleSheet extends ConsumerWidget {
  const VehicleSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(vehicleListProvider);
    final active = ref.watch(vehiclesProvider), archived = ref.watch(archivedVehiclesProvider);
    final chosen = ref.watch(chosenVehicleProvider);
    final beneath = beneathSheet(state);
    final attention = ref.watch(careCueProvider(null))?.attention ?? 0;
    // Takes the sheet's place in the browser's history, so Back returns to the page underneath.
    void leaveFor(void Function() go) => Router.neglect(context, go);
    return SheetFrame(
      state: state,
      title: (strings) => strings.chooseVehicle,
      builder: (context, strings, close) {
        void choose(String? id) {
          final destination = ref.read(destinationProvider);
          ref.read(vehicleChoiceProvider.notifier).choose(id);
          // The pages that manage vehicles are about one vehicle or none, so a choice leaves them.
          beneath.startsWith(Routes.vehicles) ? leaveFor(() => context.go(destination.path)) : close();
        }

        return [
          if (!list.hasValue)
            _Message(list.isLoading ? strings.openingVehicles : strings.vehiclesUnreachable)
          else if (active.isEmpty)
            _Message(archived.isEmpty ? strings.noVehicles : strings.noActiveVehicles),
          if (active.length > 1)
            ActionRow(
              picture: SizedBox(
                width: VehicleThumbnail.widthOf(context),
                child: Center(child: SignalIcon(SignalIcons.garage, size: 26, color: Signal.of(context).action)),
              ),
              title: strings.allVehicles,
              subtitle: [
                strings.activeCount(active.length),
                if (attention > 0) strings.careAttention(attention),
              ].join(' · '),
              selected: chosen == null,
              trailing: chosen == null ? SignalIcons.check : null,
              onPressed: () => choose(null),
            ),
          for (final vehicle in active) ...[
            VehicleRow(
              vehicle,
              selected: vehicle.id == chosen?.id,
              trailing: vehicle.id == chosen?.id ? SignalIcons.check : null,
              onPressed: () => choose(vehicle.id),
            ),
            if (ref.watch(careCueProvider(vehicle.id)) case final cue? when cue.urgent)
              CareCueLine(
                cue,
                onPressed: () {
                  ref.read(vehicleChoiceProvider.notifier).choose(vehicle.id);
                  leaveFor(() => context.go(Routes.care));
                },
              ),
          ],
          if (list.hasValue) ...[
            const SizedBox(height: 14),
            ActionButton(
              label: strings.addVehicle,
              onPressed: () => leaveFor(() => openForm(context, Routes.newVehicle, beneath)),
            ),
            if (active.isNotEmpty || archived.isNotEmpty) ...[
              const SizedBox(height: 10),
              ManageVehiclesRow(onPressed: () => leaveFor(() => context.go(Routes.vehicles))),
            ],
          ],
        ];
      },
    );
  }
}

/// The way to every vehicle, including archived ones.
class ManageVehiclesRow extends ConsumerWidget {
  const ManageVehiclesRow({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final active = ref.watch(vehiclesProvider).length, archived = ref.watch(archivedVehiclesProvider).length;
    return ActionRow(
      title: strings.manageVehicles,
      subtitle: [strings.activeCount(active), if (archived > 0) strings.archivedCount(archived)].join(', '),
      trailing: SignalIcons.right,
      onPressed: onPressed,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.sm),
    child: Text(text, style: sans(15, color: Signal.of(context).muted)),
  );
}
