import 'package:flutter/widgets.dart';

import 'signal.dart';

/// A panel that lists a few facts, under the name of what they are about.
class FactPanel extends StatelessWidget {
  const FactPanel({super.key, this.label, this.title, required this.facts});
  final String? label, title;
  final Map<String, String> facts;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(Space.lg, title == null ? 5 : Space.lg, Space.lg, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (label case final label?) Text(label, style: sans(13, color: signal.muted)),
            if (title case final title?) ...[
              const SizedBox(height: 3),
              Text(title, style: reading(30, color: signal.ink)),
              const SizedBox(height: 13),
            ],
            for (final (index, MapEntry(:key, :value)) in facts.entries.indexed)
              _row(signal, key, value, line: index > 0 || title != null),
          ],
        ),
      ),
    );
  }

  Widget _row(Signal signal, String name, String value, {required bool line}) => DecoratedBox(
    decoration: BoxDecoration(
      border: line ? Border(top: BorderSide(color: signal.line)) : null,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: MergeSemantics(
        // A long value moves below its label instead of squeezing it.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 14,
          children: [
            Text(name, style: sans(15, color: signal.muted)),
            Text(
              value,
              style: sans(15, weight: FontWeight.w600, color: signal.ink),
            ),
          ],
        ),
      ),
    ),
  );
}
