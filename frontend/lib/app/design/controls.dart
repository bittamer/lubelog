import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/generated/strings.dart';
import 'icons.dart';
import 'signal.dart';

enum ActionStyle { filled, outlined }

/// A full-width action. A null [onPressed] keeps its colors, so a busy label stays readable.
class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.style = ActionStyle.filled,
    this.icon,
  });
  final String label;
  final SignalIcons? icon;
  final VoidCallback? onPressed;
  final ActionStyle style;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final filled = style == ActionStyle.filled;
    final ink = filled ? signal.onAction : signal.ink;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(double.infinity, 52)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm)),
        backgroundColor: WidgetStatePropertyAll(filled ? signal.action : const Color(0x00000000)),
        foregroundColor: WidgetStatePropertyAll(ink),
        overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: .1)),
        textStyle: WidgetStatePropertyAll(sans(filled ? 17 : 16, weight: FontWeight.w600, height: 1.2)),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: Radii.control,
            side: states.contains(WidgetState.focused)
                ? BorderSide(color: signal.ink, width: 2, strokeAlign: 2)
                : filled
                ? BorderSide.none
                : BorderSide(color: signal.muted),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: Text(label, textAlign: TextAlign.center)),
          if (icon case final icon?) ...[const SizedBox(width: 9), SignalIcon(icon, size: 18, color: ink)],
        ],
      ),
    );
  }
}

/// A labelled text field. Password fields get a Show button.
class LabelledField extends StatefulWidget {
  const LabelledField({
    super.key,
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.autofillHint,
    required this.textInputAction,
    this.secret = false,
    this.wrong = false,
    this.onSubmitted,
  });

  final String label, autofillHint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final TextInputAction textInputAction;
  final bool secret, wrong;
  final VoidCallback? onSubmitted;

  @override
  State<LabelledField> createState() => _LabelledFieldState();
}

class _LabelledFieldState extends State<LabelledField> {
  late bool _hidden = widget.secret;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: Radii.control,
      borderSide: BorderSide(color: color, width: width),
    );
    final strings = Strings.of(context);
    final submit = widget.onSubmitted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            widget.label,
            style: sans(15, weight: FontWeight.w500, color: signal.ink),
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          label: widget.label,
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            keyboardType: widget.secret ? TextInputType.visiblePassword : TextInputType.text,
            textInputAction: widget.textInputAction,
            autofillHints: [widget.autofillHint],
            inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
            onSubmitted: submit == null ? null : (_) => submit(),
            style: sans(17, height: 1.25, color: signal.ink),
            decoration: InputDecoration(
              filled: true,
              fillColor: signal.panel,
              hoverColor: const Color(0x00000000),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              enabledBorder: widget.wrong ? border(signal.bad, 1.5) : border(signal.muted, 1),
              focusedBorder: widget.wrong ? border(signal.bad, 2.5) : border(signal.action, 2),
              suffixIconConstraints: const BoxConstraints(minHeight: touchTarget),
              suffixIcon: widget.secret
                  ? Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: TextButton(
                        onPressed: () => setState(() => _hidden = !_hidden),
                        style: TextButton.styleFrom(
                          foregroundColor: signal.action,
                          minimumSize: const Size(56, touchTarget),
                          shape: const RoundedRectangleBorder(borderRadius: Radii.control),
                          textStyle: sans(14, weight: FontWeight.w600),
                        ),
                        child: Text(
                          _hidden ? strings.show : strings.hide,
                          semanticsLabel: _hidden ? strings.showPassword : strings.hidePassword,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// A choice between a few options, drawn as a recessed strip.
class SegmentedChoice<T> extends StatelessWidget {
  const SegmentedChoice({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelected,
  });
  final String label;
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: sans(14, weight: FontWeight.w500, color: signal.muted),
        ),
        const SizedBox(height: 7),
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.well,
            borderRadius: Radii.control,
            border: Border.all(color: signal.edge),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Row(
              children: [
                for (final MapEntry(key: value, value: text) in options.entries)
                  Expanded(child: _segment(signal, value, text)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _segment(Signal signal, T value, String text) {
    final on = value == selected;
    return Semantics(
      selected: on,
      inMutuallyExclusiveGroup: true,
      child: TextButton(
        onPressed: () => onSelected(value),
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, touchTarget - 2)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.xs)),
          backgroundColor: WidgetStatePropertyAll(on ? signal.panel : const Color(0x00000000)),
          foregroundColor: WidgetStatePropertyAll(on ? signal.ink : signal.muted),
          textStyle: WidgetStatePropertyAll(sans(14, weight: on ? FontWeight.w600 : FontWeight.w500)),
          shape: WidgetStateProperty.resolveWith(
            (states) => RoundedRectangleBorder(
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              side: states.contains(WidgetState.focused)
                  ? BorderSide(color: signal.ink, width: 2)
                  : on
                  ? BorderSide(color: signal.action)
                  : BorderSide.none,
            ),
          ),
        ),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

enum NoticeTone { problem, information }

/// A message that screen readers announce as it appears.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, required this.tone});
  final String text;
  final NoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final problem = tone == NoticeTone.problem;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: signal.panel,
          borderRadius: Radii.panel,
          border: Border.all(color: problem ? signal.bad : signal.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 11),
          child: Row(
            children: [
              CustomPaint(size: const Size.square(36), painter: _LampPainter(problem)),
              const SizedBox(width: 11),
              Expanded(
                child: Text(text, style: sans(15, height: 1.3, color: signal.ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The warning triangle or clock from the study, on its status color.
class _LampPainter extends CustomPainter {
  const _LampPainter(this.problem);
  final bool problem;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(size.center(Offset.zero), size.width / 2, Paint()..color = problem ? Signal.over : Signal.soon);
    final icon = problem
        ? (Path()
            ..addPolygon(const [Offset(12, 4), Offset(21, 20), Offset(3, 20)], true)
            ..addPolygon(const [Offset(12, 10), Offset(12, 14.5)], false)
            ..addPolygon(const [Offset(12, 17), Offset(12, 17.1)], false))
        : (Path()
            ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.5))
            ..addPolygon(const [Offset(12, 7), Offset(12, 12), Offset(15.5, 14)], false));
    canvas
      ..translate(size.width / 2 - 10, size.height / 2 - (problem ? 11 : 10))
      ..scale(20 / 24)
      ..drawPath(
        icon,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = problem ? Signal.onOver : Signal.onSoon,
      );
  }

  @override
  bool shouldRepaint(_LampPainter old) => old.problem != problem;
}

/// One phone-width column that scrolls when the keyboard or large text leaves too little room.
/// [footer] rests at the bottom otherwise.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.children, required this.footer});
  final List<Widget> children, footer;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 420, minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                    Padding(
                      padding: const EdgeInsets.only(top: 28),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: footer),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
