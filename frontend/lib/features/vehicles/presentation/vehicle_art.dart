import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/silhouette.dart';
import '../../../app/design/well.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/vehicles.dart';

extension VehicleClassText on VehicleClass {
  String label(Strings strings) => switch (this) {
    VehicleClass.car => strings.car,
    VehicleClass.motorcycle => strings.motorcycle,
  };
  Silhouette get silhouette => switch (this) {
    VehicleClass.car => Silhouette.car,
    VehicleClass.motorcycle => Silhouette.motorcycle,
  };
}

extension PowertrainText on Powertrain {
  String label(Strings strings) => switch (this) {
    Powertrain.combustion => strings.combustion,
    Powertrain.hybrid => strings.hybrid,
    Powertrain.plugInHybrid => strings.plugInHybrid,
    Powertrain.batteryElectric => strings.batteryElectric,
  };
  List<SignalIcons> get icons => [if (takesFuel) SignalIcons.fuel, if (plugsIn) SignalIcons.charging];
}

/// The owner's photo, or the class silhouette without one, while it loads and when it cannot load.
/// The name is always beside it, so screen readers skip the picture.
class VehiclePicture extends ConsumerWidget {
  const VehiclePicture(this.vehicle, {super.key, required this.silhouetteWidth});
  final Vehicle vehicle;
  final double silhouetteWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = vehicle.photoVersion;
    final photo = version == null
        ? null
        : ref.watch(vehiclePhotoProvider((garageId: vehicle.garageId, vehicleId: vehicle.id, version: version))).value;
    final silhouette = Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xs),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: silhouetteWidth),
          child: SilhouetteArt(vehicle.vehicleClass.silhouette),
        ),
      ),
    );
    return ExcludeSemantics(
      child: photo == null
          ? silhouette
          : Image.memory(
              photo,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              frameBuilder: (_, image, frame, _) => frame == null ? silhouette : image,
              errorBuilder: (_, _, _) => silhouette,
            ),
    );
  }
}

/// The small picture in lists and sheets.
class VehicleThumbnail extends StatelessWidget {
  const VehicleThumbnail(this.vehicle, {super.key});
  final Vehicle vehicle;

  static double widthOf(BuildContext context) => MediaQuery.sizeOf(context).width < 340 ? 62 : 76;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final width = widthOf(context);
    return Container(
      width: width,
      height: width * .61,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(borderRadius: BorderRadius.all(Radius.circular(8))),
      foregroundDecoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        border: Border.all(color: signal.edge),
      ),
      child: ColoredBox(
        color: signal.well,
        child: VehiclePicture(vehicle, silhouetteWidth: width - 14),
      ),
    );
  }
}

/// One vehicle in a list: its picture, name, class and powertrain.
class VehicleRow extends StatelessWidget {
  const VehicleRow(this.vehicle, {super.key, this.selected, this.trailing, required this.onPressed});
  final Vehicle vehicle;
  final bool? selected;
  final SignalIcons? trailing;
  final VoidCallback onPressed;

  static String describe(Vehicle vehicle, Strings strings) =>
      '${vehicle.vehicleClass.label(strings)}, ${vehicle.powertrain.label(strings)}';

  @override
  Widget build(BuildContext context) => ActionRow(
    picture: VehicleThumbnail(vehicle),
    title: vehicle.name,
    subtitle: describe(vehicle, Strings.of(context)),
    selected: selected,
    trailing: trailing,
    onPressed: onPressed,
  );
}

/// A vehicle's picture, name, class, powertrain and year, on one instrument face.
class VehicleIdentity extends StatelessWidget {
  const VehicleIdentity(this.vehicle, {super.key, this.below});
  final Vehicle vehicle;

  /// Another strip under the name.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    Widget strip(EdgeInsets padding, Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: signal.edge)),
      ),
      child: Padding(padding: padding, child: child),
    );
    return Well(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              height: (constraints.maxWidth * .54).clamp(140, 260),
              child: ClipRRect(
                borderRadius: BorderRadius.vertical(top: Radii.well.topLeft),
                child: VehiclePicture(vehicle, silhouetteWidth: (constraints.maxWidth * .72).clamp(0, 290)),
              ),
            ),
          ),
          strip(
            const EdgeInsets.fromLTRB(Space.lg, 14, Space.lg, Space.lg),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(vehicle.name, style: reading(34, color: signal.ink)),
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _Badge(vehicle.vehicleClass.label(strings)),
                    _Badge(vehicle.powertrain.label(strings), icons: vehicle.powertrain.icons),
                    if (vehicle.year case final year?) _Badge('$year'),
                  ],
                ),
              ],
            ),
          ),
          if (below case final below?) strip(const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 13), below),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.icons = const []});
  final String text;
  final List<SignalIcons> icons;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: signal.badge, borderRadius: const BorderRadius.all(Radius.circular(20))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, Space.xs, 9, Space.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            for (final icon in icons) SignalIcon(icon, size: 14, color: signal.action),
            Flexible(
              child: Text(
                text,
                style: sans(13, weight: FontWeight.w500, height: 1.2, color: signal.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
