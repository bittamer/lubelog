import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/installation.dart';
import '../../../app/platform/page.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/attachment_store.dart';
import 'file_row.dart';

/// The ways to add files. Names the ones that cannot be used and hands on the rest.
class AddFiles extends ConsumerStatefulWidget {
  const AddFiles({super.key, required this.onPicked});

  /// Null while nothing can be added.
  final void Function(List<NewFile> files)? onPicked;

  @override
  ConsumerState<AddFiles> createState() => _AddFilesState();
}

class _AddFilesState extends ConsumerState<AddFiles> {
  List<String Function(Strings strings)> _problems = const [];

  Future<void> _pick({required bool camera}) async {
    final limitMb = ref.read(installationProvider).attachmentMaxMb;
    final usable = <NewFile>[];
    final problems = <String Function(Strings strings)>[];
    try {
      for (final (:name, size: _, :bytes) in await pickFiles(maxBytes: limitMb * 1024 * 1024, camera: camera)) {
        if (bytes == null) {
          problems.add((strings) => strings.fileTooLarge(name, limitMb));
        } else if (NewFile.kindOf(bytes) case final kind?) {
          usable.add(NewFile(name: name, kind: kind, bytes: bytes));
        } else {
          problems.add((strings) => strings.fileNotUsable(name));
        }
      }
    } on Object {
      problems.add((strings) => strings.filesUnreadable);
    }
    if (!mounted) return;
    setState(() => _problems = problems);
    if (usable.isNotEmpty) widget.onPicked?.call(usable);
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final choose = ActionButton(
      label: strings.chooseFiles,
      icon: SignalIcons.attach,
      style: ActionStyle.outlined,
      onPressed: widget.onPicked == null ? null : () => _pick(camera: false),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_problems.isNotEmpty)
          Semantics(
            container: true,
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final problem in _problems) FieldProblem(problem(strings))],
              ),
            ),
          ),
        if (canTakePhoto)
          ActionPair(
            ActionButton(
              label: strings.takePhoto,
              icon: SignalIcons.camera,
              style: ActionStyle.outlined,
              onPressed: widget.onPicked == null ? null : () => _pick(camera: true),
            ),
            choose,
          )
        else
          choose,
      ],
    );
  }
}
