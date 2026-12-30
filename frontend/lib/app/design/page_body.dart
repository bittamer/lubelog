import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'signal.dart';

/// The scrolling content of a page inside the shell. The bar floats over its end, so the padding
/// below clears whatever the shell reports as covered.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.inset = Space.lg});
  final List<Widget> children;

  /// Space on both sides on phones.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= railBreakpoint;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        wide ? Space.xl : inset,
        wide ? 20 : 0,
        wide ? Space.xl : inset,
        MediaQuery.paddingOf(context).bottom + 28,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 592),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }
}

/// A page body for any number of rows. It builds only those in view.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.itemCount, required this.itemBuilder});
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= railBreakpoint;
    final side = wide ? Space.xl : Space.lg;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(side, wide ? 20 : 0, side, MediaQuery.paddingOf(context).bottom + 28),
      itemCount: itemCount,
      itemBuilder: (context, index) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 592),
          child: SizedBox(width: double.infinity, child: itemBuilder(context, index)),
        ),
      ),
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.action});
  final String text;

  /// A round button at the end of the line.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final title = Semantics(
      header: true,
      child: Text(
        text,
        style: sans(24, weight: FontWeight.w600, height: 1.2, color: Signal.of(context).ink),
      ),
    );
    if (action case final action?) {
      return Padding(
        padding: const EdgeInsets.only(top: Space.xs),
        child: Row(
          children: [
            Expanded(child: title),
            // Its icon ends where the text below it does.
            Transform.translate(offset: const Offset(13, 0), child: action),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: title,
    );
  }
}

/// The way up from a page that sits below another one.
class BackLink extends StatelessWidget {
  const BackLink(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Transform.translate(
        offset: const Offset(-Space.sm, 0),
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.sm)),
            foregroundColor: WidgetStatePropertyAll(signal.action),
            overlayColor: WidgetStatePropertyAll(signal.action.withValues(alpha: .1)),
            shape: WidgetStateProperty.resolveWith(
              (states) => RoundedRectangleBorder(
                borderRadius: Radii.control,
                side: states.contains(WidgetState.focused) ? BorderSide(color: signal.ink, width: 2) : BorderSide.none,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Space.xs,
            children: [
              SignalIcon(SignalIcons.left, size: 18, color: signal.action),
              Flexible(
                child: Text(label, style: sans(15, weight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: sans(16, weight: FontWeight.w600, height: 1.25, color: Signal.of(context).ink),
      ),
    ),
  );
}

/// A destination with no records behind it yet. It says what will appear, without asking for more.
class EmptyDestination extends StatelessWidget {
  const EmptyDestination({
    super.key,
    required this.title,
    required this.icon,
    required this.heading,
    required this.text,
  });
  final String title, heading, text;
  final SignalIcons icon;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      PageTitle(title),
      const SizedBox(height: 20),
      EmptyNote(icon: icon, heading: heading, text: text),
    ],
  );
}

/// The part of an empty page that says what will appear.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.icon, required this.heading, required this.text});
  final String heading, text;
  final SignalIcons icon;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SignalIcon(icon, size: 30, color: signal.action),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading,
                style: sans(17, weight: FontWeight.w600, height: 1.25, color: signal.ink),
              ),
              const SizedBox(height: 2),
              Text(text, style: sans(15, color: signal.muted)),
            ],
          ),
        ),
      ],
    );
  }
}

/// A full-width row that leads somewhere or chooses something.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    this.leading,
    this.picture,
    required this.title,
    this.subtitle,
    this.details,
    this.trailing,
    this.selected,
    required this.onPressed,
  });
  final SignalIcons? leading, trailing;

  /// Takes the place of [leading].
  final Widget? picture;
  final String title;
  final String? subtitle;

  /// More under the title than one line of text.
  final Widget? details;

  /// Null when the row is not one of several choices.
  final bool? selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(double.infinity, 60)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 7)),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? RoundedRectangleBorder(
                      borderRadius: Radii.control,
                      side: BorderSide(color: signal.ink, width: 2),
                    )
                  : LinearBorder.top(side: BorderSide(color: signal.line)),
            ),
          ),
          child: Row(
            children: [
              if (picture case final picture?) ...[
                picture,
                const SizedBox(width: Space.md),
              ] else if (leading case final icon?) ...[
                SizedBox(
                  width: 34,
                  child: Center(child: SignalIcon(icon, size: 26, color: signal.action)),
                ),
                const SizedBox(width: Space.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: sans(15, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                    ),
                    if (subtitle case final subtitle?) Text(subtitle, style: sans(13, color: signal.muted)),
                    ?details,
                  ],
                ),
              ),
              if (trailing case final icon?) ...[
                const SizedBox(width: Space.md),
                SignalIcon(icon, color: signal.action),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
