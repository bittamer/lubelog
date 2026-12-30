import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/generated/strings.dart';
import '../features/auth/domain/auth_state.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/care/domain/due.dart';
import '../features/notifications/domain/notification_preferences.dart';
import '../features/sync/domain/sync_controller.dart';
import '../features/sync/presentation/sync_indicator.dart';
import '../features/vehicles/domain/vehicle_choice.dart';
import '../features/vehicles/domain/vehicles.dart';
import 'design/icons.dart';
import 'design/signal.dart';
import 'design/wordmark.dart';
import 'destination.dart';
import 'router.dart';
import 'sheet.dart';

/// Header, navigation and the current page. Phones get a bottom bar, wider windows a rail.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.location, required this.navigation});
  final String location;
  final StatefulNavigationShell navigation;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  void _sync() {
    if (!mounted) return;
    if (ref.read(accountIdProvider) case final account?) ref.read(syncProvider(account).notifier).sync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The router is already on its way to the sign-in screen.
    if (ref.watch(authControllerProvider) is! SignedIn) return ColoredBox(color: Signal.of(context).surface);
    final last = ref.watch(destinationProvider);
    final index = widget.navigation.currentIndex;
    final inSettings = index == Destination.values.length;
    final current = Destination.values.elementAtOrNull(index);
    final navigation = _Navigation(current: current, onAdd: () => openSheet(context, Sheet.add, widget.location));
    final header = _Header(
      inSettings: inSettings,
      onVehicles: () => openSheet(context, Sheet.vehicles, widget.location),
      onSync: () => openSheet(context, Sheet.sync, widget.location),
      // Settings is no destination of its own. Its button leads in and back out.
      onSettings: () => context.go(inSettings ? last.path : Routes.settings),
    );

    if (MediaQuery.sizeOf(context).width < railBreakpoint) {
      return Scaffold(
        extendBody: true,
        bottomNavigationBar: _BottomBar(navigation),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              header,
              Expanded(child: widget.navigation),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            header,
            Expanded(
              child: Row(
                children: [
                  _Rail(navigation),
                  Expanded(child: widget.navigation),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.inSettings, required this.onVehicles, required this.onSync, required this.onSettings});
  final bool inSettings;
  final VoidCallback onVehicles, onSync, onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final chosen = ref.watch(chosenVehicleProvider);
    final wide = width >= railBreakpoint, slim = width < 340;
    final sync = ref.watch(syncSignalProvider);
    final indicator = sync == null ? null : SyncIndicator(sync, onPressed: onSync);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: wide ? Border(bottom: BorderSide(color: signal.line)) : null,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(wide ? 20 : Space.lg, Space.xs, wide ? Space.md : Space.xs, Space.xs),
        child: Row(
          children: [
            // The narrowest phones have no room for both.
            if (slim && indicator != null)
              Transform.translate(offset: const Offset(-Space.md, 0), child: indicator)
            else
              Wordmark(
                width: wide
                    ? 132
                    : slim
                    ? 88
                    : 108,
              ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onVehicles,
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
                    padding: const WidgetStatePropertyAll(EdgeInsets.fromLTRB(10, 0, 6, 0)),
                    foregroundColor: WidgetStatePropertyAll(signal.ink),
                    overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .08)),
                    shape: WidgetStateProperty.resolveWith((states) => _focusable(signal, states)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      if (chosen == null && width >= (indicator == null ? 340 : 400))
                        SignalIcon(SignalIcons.garage, size: 17, color: signal.ink),
                      Flexible(
                        child: Text(
                          chosen?.name ?? strings.allVehicles,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(15, weight: FontWeight.w600),
                        ),
                      ),
                      SignalIcon(SignalIcons.down, size: 17, color: signal.ink),
                    ],
                  ),
                ),
              ),
            ),
            if (!slim) ?indicator,
            RoundButton(icon: SignalIcons.settings, label: strings.settings, on: inSettings, onPressed: onSettings),
          ],
        ),
      ),
    );
  }
}

OutlinedBorder _focusable(Signal signal, Set<WidgetState> states, {BorderSide rest = BorderSide.none}) =>
    RoundedRectangleBorder(
      borderRadius: Radii.panel,
      side: states.contains(WidgetState.focused) ? BorderSide(color: signal.ink, width: 2) : rest,
    );

/// What the bar and the rail share.
class _Navigation {
  const _Navigation({required this.current, required this.onAdd});

  /// Null while Settings or the vehicles are open.
  final Destination? current;
  final VoidCallback onAdd;
}

class _BottomBar extends StatelessWidget {
  const _BottomBar(this.navigation);
  final _Navigation navigation;

  /// How far the Add button rises above the bar.
  static const _rise = 14.0;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Stack(
      children: [
        Positioned.fill(
          top: _rise,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: signal.nav,
              border: Border(top: BorderSide(color: signal.line)),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, 7),
            child: SizedBox(
              height: 72,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final destination in Destination.values) ...[
                    if (destination == Destination.care)
                      Expanded(
                        child: _AddButton(onPressed: navigation.onAdd, height: 72, ring: signal.nav),
                      ),
                    Expanded(
                      child: _DestinationButton(
                        destination,
                        selected: destination == navigation.current,
                        height: 58,
                        labelSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail(this.navigation);
  final _Navigation navigation;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Container(
      width: 92,
      height: double.infinity,
      decoration: BoxDecoration(
        color: signal.nav,
        border: Border(right: BorderSide(color: signal.line)),
      ),
      // A phone on its side is shorter than the rail.
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.sm, Space.lg, Space.sm, Space.lg + MediaQuery.paddingOf(context).bottom),
        child: Column(
          spacing: Space.xs,
          children: [
            _AddButton(onPressed: navigation.onAdd, height: 86),
            const SizedBox(height: Space.xs),
            for (final destination in Destination.values)
              _DestinationButton(
                destination,
                selected: destination == navigation.current,
                height: 60,
                labelSize: 13,
                boxed: true,
              ),
          ],
        ),
      ),
    );
  }
}

class _DestinationButton extends ConsumerWidget {
  const _DestinationButton(
    this.destination, {
    required this.selected,
    required this.height,
    required this.labelSize,
    this.boxed = false,
  });
  final Destination destination;
  final bool selected, boxed;
  final double height, labelSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context), strings = Strings.of(context);
    final label = destination.label(strings);
    final due = destination == Destination.care ? ref.watch(careCountProvider) : null;
    final ink = selected ? signal.ink : signal.muted;
    final box = selected && boxed;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: TextButton(
          onPressed: () => context.go(destination.path),
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
            maximumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            backgroundColor: WidgetStatePropertyAll(box ? signal.panel : const Color(0x00000000)),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .08)),
            shape: WidgetStateProperty.resolveWith(
              (states) => _focusable(signal, states, rest: box ? BorderSide(color: signal.line) : BorderSide.none),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 3,
            children: [
              _Counted(
                due,
                ring: box ? signal.panel : signal.nav,
                child: SignalIcon(destination.icon, color: selected ? signal.action : signal.muted),
              ),
              _NavigationLabel(
                label,
                semantics: due == null ? null : '$label, ${strings.careAttention(due.count)}',
                size: labelSize,
                color: ink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An icon with how many things need attention on its corner, in the color of the most urgent.
/// The label below says it in words.
class _Counted extends StatelessWidget {
  const _Counted(this.due, {required this.ring, required this.child});
  final ({int count, DueStatus status})? due;

  /// Separates the count from the icon.
  final Color ring;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final due = this.due;
    if (due == null) return child;
    final (fill, ink) = switch (due.status) {
      DueStatus.overdue => (Signal.over, Signal.onOver),
      DueStatus.due => (Signal.of(context).action, Signal.of(context).onAction),
      _ => (Signal.soon, Signal.onSoon),
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: 15,
          top: -8,
          child: Container(
            constraints: const BoxConstraints(minWidth: 18),
            height: 18,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: const BorderRadius.all(Radius.circular(9)),
              boxShadow: [BoxShadow(color: ring, spreadRadius: 2)],
            ),
            child: ExcludeSemantics(
              child: Text(
                due.count > 9 ? '9+' : '${due.count}',
                textScaler: TextScaler.noScaling,
                style: sans(12, weight: FontWeight.w600, height: 1, color: ink),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed, required this.height, this.ring});
  final VoidCallback onPressed;
  final double height;

  /// Separates the button from the page where it rises above the bar.
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
        maximumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        overlayColor: const WidgetStatePropertyAll(Color(0x00000000)),
        shape: WidgetStateProperty.resolveWith((states) => _focusable(signal, states)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 3,
        children: [
          Container(
            width: ring == null ? 56 : 50,
            height: ring == null ? 56 : 50,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: signal.accent,
              boxShadow: [if (ring case final ring?) BoxShadow(color: ring, spreadRadius: 4)],
            ),
            child: Center(child: SignalIcon(SignalIcons.add, color: signal.onAction)),
          ),
          _NavigationLabel(Strings.of(context).add, size: ring == null ? 13 : 12, color: signal.ink),
        ],
      ),
    );
  }
}

/// Labels grow only a little with the text size and shrink to fit, because five share one row.
class _NavigationLabel extends StatelessWidget {
  const _NavigationLabel(this.text, {this.semantics, required this.size, required this.color});
  final String text;

  /// What screen readers say instead.
  final String? semantics;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: SizedBox(
      width: double.infinity,
      height: size * 1.5,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          semanticsLabel: semantics,
          maxLines: 1,
          style: sans(size, weight: FontWeight.w500, height: 1.2, color: color),
        ),
      ),
    ),
  );
}
