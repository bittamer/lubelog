import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';

/// The one number a reading is about, as large as an instrument shows it.
class ReadingField extends StatefulWidget {
  const ReadingField({
    super.key,
    required this.label,
    required this.unit,
    required this.controller,
    required this.onSubmitted,
    this.onChanged,
    this.problem,
  });
  final String label, unit;
  final TextEditingController controller;
  final VoidCallback onSubmitted;
  final VoidCallback? onChanged;
  final String? problem;

  @override
  State<ReadingField> createState() => _ReadingFieldState();
}

class _ReadingFieldState extends State<ReadingField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final size = MediaQuery.sizeOf(context).width < 340 ? 46.0 : 56.0;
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
        // The digits start large enough. Growing them further would push them out of the field.
        MediaQuery.withNoTextScaling(
          child: ListenableBuilder(
            listenable: _focus,
            builder: (context, field) => DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: Radii.well,
                border: widget.problem != null
                    ? Border.all(color: signal.bad, width: 2)
                    : _focus.hasFocus
                    ? Border.all(color: signal.action, width: 2)
                    : null,
              ),
              child: field,
            ),
            child: Well(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, Space.md, 18, Space.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: 10,
                  children: [
                    Expanded(
                      child: Semantics(
                        label: [widget.label, widget.unit, ?widget.problem].join('. '),
                        child: TextField(
                          controller: widget.controller,
                          focusNode: _focus,
                          autofocus: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[\d.,\s]')),
                            LengthLimitingTextInputFormatter(14),
                          ],
                          onChanged: (_) => widget.onChanged?.call(),
                          onSubmitted: (_) => widget.onSubmitted(),
                          style: reading(size, height: 64 / size, color: signal.ink),
                          decoration: const InputDecoration.collapsed(hintText: null),
                        ),
                      ),
                    ),
                    ExcludeSemantics(
                      child: Text(widget.unit, style: reading(26, color: signal.muted)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        FieldProblem(widget.problem),
      ],
    );
  }
}
