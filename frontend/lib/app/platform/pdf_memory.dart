import 'dart:typed_data';

/// The pages the next PDF turns out to have. Empty means that nothing can read it.
List<Uint8List> nextPdfPages = const [];

Future<PdfPages> openPdf(Uint8List bytes) async {
  if (nextPdfPages.isEmpty) throw const FormatException('Not a readable PDF');
  return PdfPages._(nextPdfPages);
}

class PdfPages {
  const PdfPages._(this._pages);
  final List<Uint8List> _pages;

  int get count => _pages.length;
  Future<Uint8List> picture(int page) async => _pages[page - 1];
  void close() {}
}
