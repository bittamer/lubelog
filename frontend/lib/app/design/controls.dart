import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/generated/strings.dart';
import 'icons.dart';
import 'page_body.dart';
import 'signal.dart';

/// The last two are for what cannot be undone.
enum ActionStyle { filled, outlined, danger, dangerOutlined }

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
    final filled = style == ActionStyle.filled || style == ActionStyle.danger;
    final (fill, ink, edge) = switch (style) {
      ActionStyle.filled => (signal.action, signal.onAction, signal.muted),
      ActionStyle.outlined => (const Color(0x00000000), signal.ink, signal.muted),
      ActionStyle.danger => (Signal.over, Signal.onOver, signal.muted),
      ActionStyle.dangerOutlined => (const Color(0x00000000), signal.bad, signal.bad),
    };
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(double.infinity, 52)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm)),
        backgroundColor: WidgetStatePropertyAll(fill),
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
                : BorderSide(color: edge),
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
    this.focusNode,
    this.autofillHint,
    this.textInputAction = TextInputAction.next,
    this.keyboard,
    this.capitalization = TextCapitalization.none,
    this.lines = 1,
    this.secret = false,
    this.wrong = false,
    this.problem,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String? autofillHint;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final TextInputAction textInputAction;
  final TextInputType? keyboard;
  final TextCapitalization capitalization;
  final int lines;
  final bool secret, wrong;

  /// What is wrong with this field, shown below it.
  final String? problem;
  final VoidCallback? onChanged, onSubmitted;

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
    final wrong = widget.wrong || widget.problem != null, multiline = widget.lines > 1;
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
          label: widget.problem == null ? widget.label : '${widget.label}. ${widget.problem}',
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: widget.capitalization,
            maxLines: multiline ? null : 1,
            minLines: multiline ? widget.lines : null,
            keyboardType:
                widget.keyboard ??
                (widget.secret
                    ? TextInputType.visiblePassword
                    : multiline
                    ? TextInputType.multiline
                    : TextInputType.text),
            textInputAction: multiline ? TextInputAction.newline : widget.textInputAction,
            autofillHints: [?widget.autofillHint],
            inputFormatters: [if (!multiline) FilteringTextInputFormatter.singleLineFormatter],
            onChanged: (_) => widget.onChanged?.call(),
            onSubmitted: submit == null ? null : (_) => submit(),
            style: sans(17, height: 1.25, color: signal.ink),
            decoration: InputDecoration(
              filled: true,
              fillColor: signal.panel,
              hoverColor: const Color(0x00000000),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              enabledBorder: wrong ? border(signal.bad, 1.5) : border(signal.muted, 1),
              focusedBorder: wrong ? border(signal.bad, 2.5) : border(signal.action, 2),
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
        FieldProblem(widget.problem),
      ],
    );
  }
}

/// A choice to turn on or off.
class TickRow extends StatelessWidget {
  const TickRow({super.key, required this.label, this.hint, required this.value, required this.onChanged});
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return MergeSemantics(
      child: Semantics(
        checked: value,
        child: TextButton(
          onPressed: onChanged == null ? null : () => onChanged!(!value),
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(double.infinity, touchTarget)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: Space.xs)),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => RoundedRectangleBorder(
                borderRadius: Radii.control,
                side: states.contains(WidgetState.focused) ? BorderSide(color: signal.ink, width: 2) : BorderSide.none,
              ),
            ),
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: value ? signal.action : signal.panel,
                    borderRadius: const BorderRadius.all(Radius.circular(6)),
                    border: value ? null : Border.all(color: signal.muted, width: 1.5),
                  ),
                  child: value ? Center(child: SignalIcon(SignalIcons.check, size: 18, color: signal.onAction)) : null,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: sans(15, weight: FontWeight.w500, height: 1.25, color: signal.ink),
                    ),
                    if (hint case final hint?) Text(hint, style: sans(13, color: signal.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says what is wrong with the field above. Takes no room when nothing is.
class FieldProblem extends StatelessWidget {
  const FieldProblem(this.text, {super.key});
  final String? text;

  @override
  Widget build(BuildContext context) => switch (text) {
    final text? => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: sans(14, color: Signal.of(context).bad)),
    ),
    null => const SizedBox.shrink(),
  };
}

/// A date that opens a calendar. An optional one can be cleared again.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onPressed,
    this.onClear,
    this.problem,
  });
  final String label;
  final String? value, problem;
  final VoidCallback onPressed;

  /// Null when a value is required.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            label,
            style: sans(15, weight: FontWeight.w500, color: signal.ink),
          ),
        ),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.panel,
            borderRadius: Radii.control,
            border: Border.all(color: problem == null ? signal.muted : signal.bad, width: problem == null ? 1 : 1.5),
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: [label, value ?? strings.notSet, ?problem].join('. '),
                  excludeSemantics: true,
                  onTap: onPressed,
                  child: TextButton(
                    onPressed: onPressed,
                    style: _inner(signal, const EdgeInsets.fromLTRB(14, 0, Space.xs, 0)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            value ?? strings.notSet,
                            style: sans(17, height: 1.25, color: value == null ? signal.muted : signal.ink),
                          ),
                        ),
                        if (value == null || onClear == null) ...[
                          SignalIcon(SignalIcons.date, size: 20, color: signal.action),
                          const SizedBox(width: 10),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (value != null && onClear != null)
                MergeSemantics(
                  child: Semantics(
                    label: strings.clear(label),
                    child: TextButton(
                      onPressed: onClear,
                      style: _inner(signal, EdgeInsets.zero),
                      child: SignalIcon(SignalIcons.close, size: 18, color: signal.muted),
                    ),
                  ),
                ),
            ],
          ),
        ),
        FieldProblem(problem),
      ],
    );
  }

  static ButtonStyle _inner(Signal signal, EdgeInsets padding) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(touchTarget, 51)),
    padding: WidgetStatePropertyAll(padding),
    overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
    shape: WidgetStateProperty.resolveWith(
      (states) => RoundedRectangleBorder(
        borderRadius: Radii.control,
        side: states.contains(WidgetState.focused) ? BorderSide(color: signal.action, width: 2) : BorderSide.none,
      ),
    ),
  );
}

/// The heading of a part that opens and closes.
class Disclosure extends StatelessWidget {
  const Disclosure({super.key, required this.title, required this.hint, required this.open, required this.onPressed});
  final String title, hint;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      expanded: open,
      child: ActionRow(
        title: title,
        subtitle: hint,
        trailing: open ? SignalIcons.up : SignalIcons.down,
        onPressed: onPressed,
      ),
    ),
  );
}

/// A choice between options that need room for a picture or a long name. Nothing is chosen until
/// the owner chooses.
class ChoiceGrid<T> extends StatelessWidget {
  const ChoiceGrid({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.problem,
  });
  final String label;

  /// Builds the face of each option from whether it is chosen.
  final Map<T, Widget Function(BuildContext context, bool on)> options;
  final T? selected;
  final ValueChanged<T> onSelected;
  final String? problem;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: sans(15, weight: FontWeight.w500, color: signal.ink),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth < MediaQuery.textScalerOf(context).scale(240) ? 1 : 2;
            final compact = constraints.maxWidth < 300;
            final entries = options.entries.toList();
            return Column(
              spacing: Space.sm,
              children: [
                for (var i = 0; i < entries.length; i += columns)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: Space.sm,
                      children: [
                        for (final entry in entries.skip(i).take(columns))
                          Expanded(child: _option(context, entry, compact ? 14 : 15)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        FieldProblem(problem),
      ],
    );
  }

  Widget _option(BuildContext context, MapEntry<T, Widget Function(BuildContext, bool)> entry, double size) {
    final signal = Signal.of(context);
    final on = entry.key == selected;
    return MergeSemantics(
      child: Semantics(
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          onPressed: () => onSelected(entry.key),
          style: ButtonStyle(
            // Desktop browsers would otherwise squeeze the label against the edge.
            visualDensity: VisualDensity.standard,
            minimumSize: const WidgetStatePropertyAll(Size(0, 52)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 9, vertical: Space.sm)),
            backgroundColor: WidgetStatePropertyAll(on ? signal.panel : signal.well),
            foregroundColor: WidgetStatePropertyAll(on ? signal.ink : signal.muted),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            textStyle: WidgetStatePropertyAll(sans(size, weight: on ? FontWeight.w600 : FontWeight.w500, height: 1.2)),
            shape: WidgetStateProperty.resolveWith(
              (states) => RoundedRectangleBorder(
                borderRadius: Radii.control,
                side: states.contains(WidgetState.focused)
                    ? BorderSide(color: signal.ink, width: 2)
                    : on
                    ? BorderSide(color: signal.action, width: 1.5)
                    : BorderSide(color: signal.edge),
              ),
            ),
          ),
          child: entry.value(context, on),
        ),
      ),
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

enum NoticeTone { problem, warning, information }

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
              CustomPaint(size: const Size.square(36), painter: _LampPainter(tone)),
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
  const _LampPainter(this.tone);
  final NoticeTone tone;

  @override
  void paint(Canvas canvas, Size size) {
    final problem = tone == NoticeTone.problem, triangle = tone != NoticeTone.information;
    canvas.drawCircle(size.center(Offset.zero), size.width / 2, Paint()..color = problem ? Signal.over : Signal.soon);
    final icon = triangle
        ? (Path()
            ..addPolygon(const [Offset(12, 4), Offset(21, 20), Offset(3, 20)], true)
            ..addPolygon(const [Offset(12, 10), Offset(12, 14.5)], false)
            ..addPolygon(const [Offset(12, 17), Offset(12, 17.1)], false))
        : (Path()
            ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.5))
            ..addPolygon(const [Offset(12, 7), Offset(12, 12), Offset(15.5, 14)], false));
    canvas
      ..translate(size.width / 2 - 10, size.height / 2 - (triangle ? 11 : 10))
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
  bool shouldRepaint(_LampPainter old) => old.tone != tone;
}

/// Says beside a value what is doubtful about it.
class Caution extends StatelessWidget {
  const Caution(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: SignalIcon(SignalIcons.alert, size: 16, color: signal.warn),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: sans(14, color: signal.warn)),
        ),
      ],
    );
  }
}

/// A small label that says where something stands.
class StatusTag extends StatelessWidget {
  const StatusTag(this.text, {super.key, required this.icon, this.problem = false, this.warning = false});
  final String text;
  final SignalIcons icon;
  final bool problem, warning;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final outlined = problem || warning;
    final tint = problem
        ? signal.bad
        : warning
        ? signal.warn
        : signal.action;
    final labelColor = problem
        ? signal.bad
        : warning
        ? signal.warn
        : signal.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: outlined ? null : signal.badge,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: outlined ? Border.all(color: tint) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, Space.xs, 9, Space.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            SignalIcon(icon, size: 14, color: tint),
            Flexible(
              child: Text(
                text,
                style: sans(13, weight: FontWeight.w500, height: 1.2, color: labelColor),
              ),
            ),
          ],
        ),
      ),
    );
  }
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
