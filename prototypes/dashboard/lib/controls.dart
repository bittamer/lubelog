import 'package:flutter/widgets.dart';

import 'art.dart';
import 'art_data.g.dart';
import 'fixtures.dart';
import 'tokens.dart';

/// Tap target with keyboard activation, a visible focus ring and button semantics.
class Press extends StatefulWidget {
  const Press({super.key, required this.onTap, required this.child, this.label, this.selected, this.radius = 8, this.autofocus = false});
  final VoidCallback onTap;
  final Widget child;
  final String? label;
  final bool? selected;
  final double radius;
  final bool autofocus;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.label != null ? widget.onTap : null,
      child: FocusableActionDetector(
        autofocus: widget.autofocus,
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              border: _focused ? Border.all(color: t.ink1, width: 2) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Shape and colour both carry status, so neither is needed alone.
class StatusText extends StatelessWidget {
  const StatusText(this.status, this.text, {super.key, this.size = 14});
  final Due status;
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    final color = switch (status) {
      Due.over => t.bad,
      Due.soon => t.warn,
      Due.ok => t.muted,
    };
    final icon = switch (status) {
      Due.over => iconAlert,
      Due.soon => iconClock,
      Due.ok => iconCheck,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ArtView(icon, width: 15, color: color, strokeWidth: 2.1),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: sans(size, weight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}

/// Round indicator lamp. Filled only when work needs attention.
class Lamp extends StatelessWidget {
  const Lamp(this.icon, {super.key, this.status, this.size = 40});
  final Art icon;
  final Due? status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    final (fill, ink) = switch (status) {
      Due.over => (Signal.over, const Color(0xffffffff)),
      Due.soon => (Signal.soon, Signal.onSoon),
      _ => (t.panel, t.muted),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: status == Due.over || status == Due.soon ? null : Border.all(color: t.line),
      ),
      child: ArtView(icon, width: 22, color: ink),
    );
  }
}

/// Two or three exclusive options.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.label, required this.value, required this.options, required this.onChanged});
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: sans(13, color: t.muted)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.line),
          ),
          child: Row(
            children: [
              for (final MapEntry(:key, value: text) in options.entries)
                Expanded(
                  child: Press(
                    onTap: () => onChanged(key),
                    selected: key == value,
                    label: '$label, $text',
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(color: key == value ? t.ink1 : null, borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        style: sans(14, weight: FontWeight.w500, height: 1.2, color: key == value ? t.panel : t.ink1),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
