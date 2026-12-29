import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/design/wordmark.dart';
import '../../../app/platform/page.dart';
import '../../../app/router.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/about.dart';

/// Where Odometrix comes from and the terms it is shared under.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    Widget text(String value) => Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Text(value, style: sans(15, color: signal.ink)),
    );
    return PageBody(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Transform.translate(
            offset: const Offset(-Space.sm, 0),
            child: TextButton(
              onPressed: () => context.go(Routes.settings),
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
                padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.sm)),
                foregroundColor: WidgetStatePropertyAll(signal.action),
                overlayColor: WidgetStatePropertyAll(signal.action.withValues(alpha: .1)),
                shape: WidgetStateProperty.resolveWith(
                  (states) => RoundedRectangleBorder(
                    borderRadius: Radii.control,
                    side: states.contains(WidgetState.focused)
                        ? BorderSide(color: signal.ink, width: 2)
                        : BorderSide.none,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: Space.xs,
                children: [
                  SignalIcon(SignalIcons.left, size: 18, color: signal.action),
                  Flexible(
                    child: Text(strings.settings, style: sans(15, weight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        ),
        PageTitle(strings.about),
        const SizedBox(height: 14),
        Well(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, 30, Space.lg, Space.xl),
            child: Column(
              children: [
                const Wordmark(width: 200),
                const SizedBox(height: Space.md),
                Text(strings.version(appVersion), style: sans(15, color: signal.muted)),
              ],
            ),
          ),
        ),
        SectionTitle(strings.origins),
        text(strings.originsText),
        const SizedBox(height: 14),
        ActionButton(
          label: strings.lubeLoggerLink,
          icon: SignalIcons.outside,
          style: ActionStyle.outlined,
          onPressed: () => openLink(lubeLoggerUrl),
        ),
        SectionTitle(strings.license),
        text(strings.licenseText),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.panel,
            borderRadius: Radii.panel,
            border: Border.all(color: signal.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                for (final paragraph in mitLicense)
                  Text(
                    paragraph,
                    locale: const Locale('en'),
                    style: sans(14, color: signal.ink),
                  ),
              ],
            ),
          ),
        ),
        SectionTitle(strings.typeface),
        text(strings.typefaceText),
      ],
    );
  }
}
