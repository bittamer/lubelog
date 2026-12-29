import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/platform/page.dart';
import '../../../app/platform/pdf.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/attachments.dart';

/// One photo or PDF on the full screen, large enough to read. It changes nothing.
class FileScreen extends ConsumerStatefulWidget {
  const FileScreen({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends ConsumerState<FileScreen> {
  /// Null until the PDF is open.
  PdfPages? _pdf;
  Uint8List? _opened;
  int _page = 1;
  Future<Uint8List>? _picture;

  String get _id => widget.state.uri.queryParameters['file'] ?? '';

  @override
  void dispose() {
    _pdf?.close();
    super.dispose();
  }

  /// Opens the PDF once, and shows [page] of it.
  Future<Uint8List> _show(Uint8List bytes, int page) async {
    if (!identical(_opened, bytes)) {
      _opened = bytes;
      final pdf = await openPdf(bytes);
      if (!mounted) {
        pdf.close();
        throw StateError('The page is closed.');
      }
      setState(() => _pdf = pdf);
    }
    return _pdf!.picture(page);
  }

  void _turn(int by) => setState(() {
    _page += by;
    _picture = _show(_opened!, _page);
  });

  @override
  Widget build(BuildContext context) {
    // The router is already on its way to the sign-in screen.
    if (ref.watch(accountIdProvider) == null) return ColoredBox(color: Signal.of(context).surface);
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final file = ref.watch(openedFileProvider(_id));
    final value = file.value;
    final isPdf = value?.kind == AttachmentKind.pdf;
    if (value != null && isPdf) _picture ??= _show(value.bytes, 1);
    final count = _pdf?.count ?? 1;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.xs, Space.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        value?.name ?? strings.files,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(17, weight: FontWeight.w600, height: 1.2, color: signal.ink),
                      ),
                    ),
                  ),
                  RoundButton(
                    icon: SignalIcons.close,
                    label: strings.close,
                    onPressed: () => closeForm(context, widget.state, beneathFile(widget.state)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: switch (file) {
                AsyncValue(:final value?) when isPdf => FutureBuilder(
                  future: _picture,
                  builder: (context, page) => page.hasError
                      ? _Message(SignalIcons.pdf, strings.fileNoPreview)
                      : page.hasData && page.connectionState == ConnectionState.done
                      ? _Picture(page.data!, label: value.name, paper: true, key: ValueKey(_page))
                      : _Message(SignalIcons.pdf, strings.openingFile),
                ),
                AsyncValue(:final value?) => _Picture(value.bytes, label: value.name),
                AsyncValue(:final error?) when !file.isLoading => _Message(
                  error is ApiFailure && error.code == ApiFailure.notFound ? SignalIcons.alert : SignalIcons.offline,
                  error is ApiFailure && error.code == ApiFailure.notFound ? strings.fileGone : strings.fileAway,
                  onRetry: () => ref.invalidate(openedFileProvider(_id)),
                ),
                _ => _Message(SignalIcons.image, strings.openingFile),
              },
            ),
            if (value != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: signal.nav,
                  border: Border(top: BorderSide(color: signal.line)),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Space.lg, 10, Space.lg, Space.md + MediaQuery.paddingOf(context).bottom),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isPdf && count > 1) ...[_pager(strings, signal, count), const SizedBox(height: Space.sm)],
                          ActionButton(
                            label: strings.saveCopy,
                            icon: SignalIcons.save,
                            style: ActionStyle.outlined,
                            onPressed: () =>
                                saveCopy(value.name, value.bytes, isPdf ? 'application/pdf' : 'image/jpeg'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pager(Strings strings, Signal signal, int count) {
    // A button that would lead nowhere keeps its place but cannot be pressed.
    Widget button(SignalIcons icon, String label, int by) {
      final usable = _page + by >= 1 && _page + by <= count;
      return Visibility.maintain(
        visible: usable,
        child: RoundButton(icon: icon, label: label, onPressed: () => usable ? _turn(by) : null),
      );
    }

    return Row(
      children: [
        button(SignalIcons.left, strings.previousPage, -1),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              strings.pageOf(_page, count),
              textAlign: TextAlign.center,
              style: sans(15, weight: FontWeight.w500, color: signal.ink),
            ),
          ),
        ),
        button(SignalIcons.right, strings.nextPage, 1),
      ],
    );
  }
}

/// A picture that can be pinched, scrolled or double-tapped larger.
class _Picture extends StatefulWidget {
  const _Picture(this.bytes, {super.key, required this.label, this.paper = false});
  final Uint8List bytes;
  final String label;

  /// White pages need an edge on a light background.
  final bool paper;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  final _view = TransformationController();
  Offset _tapped = Offset.zero;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _toggle() {
    const zoom = 2.5;
    _view.value = _view.value.isIdentity()
        ? (Matrix4.identity()
            ..translateByDouble(_tapped.dx * (1 - zoom), _tapped.dy * (1 - zoom), 0, 1)
            ..scaleByDouble(zoom, zoom, 1, 1))
        : Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final image = Image.memory(
      widget.bytes,
      semanticLabel: widget.label,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (context, _, _) => _Message(SignalIcons.image, Strings.of(context).fileNoPreview),
    );
    return GestureDetector(
      onDoubleTapDown: (details) => _tapped = details.localPosition,
      onDoubleTap: _toggle,
      child: InteractiveViewer(
        transformationController: _view,
        maxScale: 8,
        child: widget.paper
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(border: Border.all(color: signal.edge)),
                    child: image,
                  ),
                ),
              )
            : SizedBox.expand(child: image),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.icon, this.text, {this.onRetry});
  final SignalIcons icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 292),
          child: Column(
            spacing: Space.md,
            children: [
              SignalIcon(icon, size: 36, color: signal.action),
              Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: sans(15, color: signal.ink),
                ),
              ),
              if (onRetry case final onRetry?)
                ActionButton(label: Strings.of(context).tryAgain, style: ActionStyle.outlined, onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}
