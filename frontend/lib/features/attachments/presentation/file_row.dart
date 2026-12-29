import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/sheet.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';

/// One attached file: its picture, name, kind and size, and a button to take it away.
class FileRow extends ConsumerWidget {
  const FileRow({
    super.key,
    required this.name,
    required this.kind,
    required this.size,
    this.photo,
    this.problem,
    this.tag,
    required this.onOpen,
    required this.onRemove,
    this.below,
  });
  final String name;
  final AttachmentKind kind;
  final int size;

  /// The photo itself, if it is at hand.
  final Uint8List? photo;
  final String? problem;
  final Widget? tag;
  final VoidCallback onOpen;

  /// Null when it cannot be taken away now.
  final VoidCallback? onRemove;

  /// Shown under the row, inside its lines.
  final Widget? below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final what = kind == AttachmentKind.pdf ? 'PDF' : strings.photoFile;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: signal.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Semantics(
                    hint: strings.openFile(name),
                    child: TextButton(
                      onPressed: onOpen,
                      style: ButtonStyle(
                        minimumSize: const WidgetStatePropertyAll(Size(double.infinity, 68)),
                        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: Space.sm)),
                        overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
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
                        spacing: Space.md,
                        children: [
                          _Thumbnail(kind, photo),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: sans(15, weight: FontWeight.w600, height: 1.25, color: signal.ink),
                                ),
                                Text(
                                  '$what · ${ref.watch(formatsProvider).fileSize(size)}',
                                  style: sans(13, color: signal.muted),
                                ),
                                if (problem case final problem?) Text(problem, style: sans(14, color: signal.bad)),
                                if (tag case final tag?) Padding(padding: const EdgeInsets.only(top: 5), child: tag),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (onRemove case final onRemove?)
                RoundButton(icon: SignalIcons.close, label: strings.removeFile(name), onPressed: onRemove),
            ],
          ),
          ?below,
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.kind, this.photo);
  final AttachmentKind kind;
  final Uint8List? photo;

  static const _side = 52.0;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    const radius = BorderRadius.all(Radius.circular(8));
    final icon = Center(
      child: SignalIcon(
        kind == AttachmentKind.pdf ? SignalIcons.pdf : SignalIcons.image,
        size: 26,
        color: signal.action,
      ),
    );
    return Container(
      width: _side,
      height: _side,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: radius, color: signal.well),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: signal.edge),
      ),
      // The name is beside it.
      child: ExcludeSemantics(
        child: photo == null
            ? icon
            : Image.memory(
                photo!,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                // A whole photo from a camera would take 50 MB once decoded.
                cacheWidth: (_side * MediaQuery.devicePixelRatioOf(context)).ceil(),
                gaplessPlayback: true,
                frameBuilder: (_, image, frame, _) => frame == null ? icon : image,
                errorBuilder: (_, _, _) => icon,
              ),
      ),
    );
  }
}

/// Rows with a line under the last one.
class FileRows extends StatelessWidget {
  const FileRows({super.key, required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => rows.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Signal.of(context).line)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          ),
        );
}

/// Two actions side by side where both have room.
class ActionPair extends StatelessWidget {
  const ActionPair(this.first, this.second, {super.key});
  final Widget first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < MediaQuery.textScalerOf(context).scale(290)
        ? Column(spacing: 10, crossAxisAlignment: CrossAxisAlignment.stretch, children: [first, second])
        : Row(
            spacing: 10,
            children: [
              Expanded(child: first),
              Expanded(child: second),
            ],
          ),
  );
}

/// The label for a file storage refused.
class NotStoredTag extends StatelessWidget {
  const NotStoredTag({super.key});

  @override
  Widget build(BuildContext context) =>
      StatusTag(Strings.of(context).notStored, icon: SignalIcons.alert, problem: true);
}
