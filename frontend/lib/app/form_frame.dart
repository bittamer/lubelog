import 'package:material_ui/material_ui.dart';

import '../core/l10n/generated/strings.dart';
import 'design/icons.dart';
import 'design/signal.dart';
import 'sheet.dart';

/// A form on the full screen, without the bar. The save action stays in reach below it.
class FormFrame extends StatelessWidget {
  const FormFrame({
    super.key,
    required this.title,
    required this.onClose,
    required this.children,
    this.action,
    this.keepNoticeVisible = false,
  });
  final String title;
  final VoidCallback onClose;
  final List<Widget> children;
  final Widget? action;
  final bool keepNoticeVisible;

  static Widget _column(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: child),
  );

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final footer = action == null
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              color: signal.nav,
              border: Border(top: BorderSide(color: signal.line)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(Space.lg, 10, Space.lg, Space.md + MediaQuery.paddingOf(context).bottom),
              child: _column(action!),
            ),
          );
    // Keep Undo above the save action when continuing straight into another form.
    return Scaffold(
      bottomNavigationBar: keepNoticeVisible && footer != null
          ? Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
              child: footer,
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.xs, Space.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: sans(20, weight: FontWeight.w600, height: 1.2, color: signal.ink),
                      ),
                    ),
                  ),
                  RoundButton(icon: SignalIcons.close, label: Strings.of(context).close, onPressed: onClose),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.xs,
                  Space.lg,
                  20 + (action == null ? MediaQuery.paddingOf(context).bottom : 0),
                ),
                child: _column(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
              ),
            ),
            if (footer != null && !keepNoticeVisible) footer,
          ],
        ),
      ),
    );
  }
}
