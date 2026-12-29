import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// PDF.js, served from here like everything else and loaded with the first PDF. The directory name
/// belongs to frontend/web-assets.sha256, and tools/build-web.sh fails when the two disagree.
const _directory = 'pdfjs-6.5.438';

String _address(String file) => Uri.parse(web.document.baseURI).resolve('$_directory/$file').toString();

Future<_PdfJs>? _library;

Future<_PdfJs> _load() async {
  final library = _PdfJs((await importModule(_address('pdf.js').toJS).toDart));
  library.options.workerSrc = _address('pdf.worker.js');
  return library;
}

/// Throws when the file is damaged, encrypted or not a PDF at all.
Future<PdfPages> openPdf(Uint8List bytes) async {
  // Not kept after a failure, so the next PDF tries again.
  final loading = _library ??= _load();
  final _PdfJs library;
  try {
    library = await loading;
  } on Object {
    _library = null;
    rethrow;
  }
  // Its worker takes the bytes away, so it gets its own.
  final opening = library.open(_Source(data: Uint8List.fromList(bytes).toJS, wasmUrl: _address(''), enableXfa: false));
  return PdfPages._(opening, await opening.promise.toDart);
}

class PdfPages {
  PdfPages._(this._opening, this._document);
  final _Opening _opening;
  final _Document _document;

  int get count => _document.numPages;

  /// Page [page], counted from 1, sharp enough to zoom into, as a PNG.
  Future<Uint8List> picture(int page) async {
    final source = await _document.getPage(page).toDart;
    final natural = source.viewport(_Scale(scale: 1));
    // About 200 dots per inch for A4, and never more than phones can draw at once.
    final scale = min(1650 / natural.width, sqrt(8000000 / (natural.width * natural.height)));
    final viewport = source.viewport(_Scale(scale: scale));
    final canvas = web.HTMLCanvasElement()
      ..width = viewport.width.ceil()
      ..height = viewport.height.ceil();
    await source.render(_Drawing(canvas: canvas, viewport: viewport)).promise.toDart;
    final url = canvas.toDataURL('image/png');
    canvas
      ..width = 0
      ..height = 0; // Safari counts every canvas against a small budget.
    source.cleanup();
    return UriData.parse(url).contentAsBytes();
  }

  void close() => _opening.destroy();
}

extension type _PdfJs(JSObject _) implements JSObject {
  @JS('GlobalWorkerOptions')
  external _Options get options;
  @JS('getDocument')
  external _Opening open(_Source source);
}

extension type _Options(JSObject _) implements JSObject {
  external set workerSrc(String address);
}

extension type _Source._(JSObject _) implements JSObject {
  external factory _Source({JSUint8Array data, String wasmUrl, bool enableXfa});
}

extension type _Opening(JSObject _) implements JSObject {
  external JSPromise<_Document> get promise;
  external JSPromise<JSAny?> destroy();
}

extension type _Document(JSObject _) implements JSObject {
  external int get numPages;
  external JSPromise<_Page> getPage(int page);
}

extension type _Page(JSObject _) implements JSObject {
  @JS('getViewport')
  external _Viewport viewport(_Scale scale);
  external _Rendering render(_Drawing drawing);
  external void cleanup();
}

extension type _Scale._(JSObject _) implements JSObject {
  external factory _Scale({num scale});
}

extension type _Viewport(JSObject _) implements JSObject {
  external double get width;
  external double get height;
}

extension type _Drawing._(JSObject _) implements JSObject {
  external factory _Drawing({web.HTMLCanvasElement canvas, _Viewport viewport});
}

extension type _Rendering(JSObject _) implements JSObject {
  external JSPromise<JSAny?> get promise;
}
