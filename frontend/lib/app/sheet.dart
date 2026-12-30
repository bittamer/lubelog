import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/generated/strings.dart';
import 'design/icons.dart';
import 'design/signal.dart';
import 'platform/page.dart';
import 'router.dart';

/// A bottom sheet with its own address, so the browser's Back button closes it and nothing else.
class SheetPage extends Page<void> {
  const SheetPage({required super.key, required this.child});
  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) {
    final duration = Motion.of(context, Motion.sheet);
    return ModalBottomSheetRoute<void>(
      settings: this,
      builder: (context) => child,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0x00000000),
      elevation: 0,
      modalBarrierColor: const Color(0x80000000),
      barrierLabel: Strings.of(context).close,
      constraints: const BoxConstraints(maxWidth: 480),
      sheetAnimationStyle: AnimationStyle(duration: duration, reverseDuration: duration),
    );
  }
}

/// The panel inside a [SheetPage]. Every way out of it goes through [_close].
class SheetFrame extends StatefulWidget {
  const SheetFrame({super.key, required this.title, required this.state, required this.builder});
  final String Function(Strings) title;

  /// The address that opened the sheet.
  final GoRouterState state;
  final List<Widget> Function(BuildContext context, Strings strings, VoidCallback close) builder;

  @override
  State<SheetFrame> createState() => _SheetFrameState();
}

class _SheetFrameState extends State<SheetFrame> {
  bool _closing = false;

  void _close() {
    // A second tap during the animation would step back past the page underneath.
    if (_closing || !mounted) return;
    _closing = true;
    // Step back over the entry that opening added. After a reload or from a link there may be
    // nothing of ours behind it, so replace the entry instead.
    if (openedInApp(widget.state) && stepBack()) return;
    Router.neglect(context, () => context.go(beneathSheet(widget.state)));
  }

  /// The keyboard would otherwise hide a field and its button.
  static double _covered(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: widget.title(strings),
        child: Material(
          color: signal.panel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 20 + _covered(context)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          widget.title(strings),
                          style: sans(18, weight: FontWeight.w600, height: 1.2, color: signal.ink),
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(13, 0),
                      child: RoundButton(icon: SignalIcons.close, label: strings.close, onPressed: _close),
                    ),
                  ],
                ),
                const SizedBox(height: Space.xs),
                ...widget.builder(context, strings, _close),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon that is a button by itself, so it needs a spoken label.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.on = false,
    this.strong = false,
  });
  final SignalIcons icon;
  final String label;
  final VoidCallback onPressed;

  /// [on] says that it is chosen. [strong] only gives it the color of an action.
  final bool on, strong;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return MergeSemantics(
      child: Semantics(
        label: label,
        selected: on ? true : null,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size.square(touchTarget)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .08)),
            shape: WidgetStateProperty.resolveWith(
              (states) => CircleBorder(
                side: states.contains(WidgetState.focused) ? BorderSide(color: signal.ink, width: 2) : BorderSide.none,
              ),
            ),
          ),
          child: SignalIcon(icon, color: on || strong ? signal.action : signal.muted),
        ),
      ),
    );
  }
}
