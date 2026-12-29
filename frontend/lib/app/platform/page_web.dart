import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

typedef PickedFile = ({String name, int size, Uint8List? bytes});

/// Defined in web/boot.js, which needs the saved theme and language before Flutter starts.
@JS('odx')
external _Boot get _boot;

extension type _Boot(JSObject _) implements JSObject {
  external String? read(String name);
  external void write(String name, String value);
  external void forget(String name);
  external String? timeZone();
  external void paintPage(String theme, String language);
}

String? readPreference(String name) => _boot.read(name);
void savePreference(String name, String value) => _boot.write(name, value);
void forgetPreference(String name) => _boot.forget(name);

/// The browser's time zone, such as Asia/Jakarta, or null when it does not say.
String? get timeZone => _boot.timeZone();

/// Whether the browser promises not to clear this origin's storage by itself. With [ask], request
/// that first. Null when the browser has no such promise to give.
Future<bool?> keepsStorage({required bool ask}) async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    return ask && (await storage.persist().toDart).toDart;
  } on Object {
    return null;
  }
}

void paintPage({required bool light, required String language}) => _boot.paintPage(light ? 'light' : 'dark', language);
void usePathUrls() => usePathUrlStrategy();
void openLink(String url) => web.window.open(url, '_blank', 'noopener,noreferrer');

/// Leave the app for another page in this tab, such as the identity provider.
void visitPage(String url) {
  // Back may wake this page exactly as it was, still waiting to leave. Start it afresh instead.
  web.window.addEventListener(
    'pageshow',
    ((web.PageTransitionEvent event) {
      if (event.persisted) web.window.location.reload();
    }).toJS,
  );
  web.window.location.assign(url);
}

/// The same without leaving this page in the history, so that Back does not lead forward again.
void replacePage(String url) => web.window.location.replace(url);

/// Let the owner choose or take a photo. Null when they cancel. A file over [maxBytes] is not read,
/// so its bytes are null.
Future<({int size, Uint8List? bytes})?> pickPhoto({required int maxBytes}) async {
  final picked = await _pick(accept: _photos, maxBytes: maxBytes);
  return picked.isEmpty ? null : (size: picked.first.size, bytes: picked.first.bytes);
}

/// Let the owner choose photos and PDFs, or take one photo with [camera]. Empty when they cancel.
/// Files over [maxBytes] are not read, so their bytes are null.
Future<List<PickedFile>> pickFiles({required int maxBytes, required bool camera}) =>
    _pick(accept: camera ? _photos : '$_photos,application/pdf', maxBytes: maxBytes, camera: camera, multiple: !camera);

/// Naming the types makes iOS convert its own format to JPEG.
const _photos = 'image/jpeg,image/png,image/webp';

/// Whether asking for the camera opens one. Elsewhere it would only show the same file picker.
bool get canTakePhoto => web.window.matchMedia('(pointer: coarse)').matches;

Future<List<PickedFile>> _pick({
  required String accept,
  required int maxBytes,
  bool camera = false,
  bool multiple = false,
}) {
  final done = Completer<List<PickedFile>>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..multiple = multiple;
  if (camera) input.setAttribute('capture', 'environment');
  input.style.display = 'none';

  Future<void> read() async {
    try {
      final files = input.files;
      done.complete([
        for (var i = 0; i < (files?.length ?? 0); i++)
          if (files!.item(i) case final file?)
            (
              name: file.name,
              size: file.size,
              bytes: file.size > maxBytes ? null : (await file.arrayBuffer().toDart).toDart.asUint8List(),
            ),
      ]);
    } on Object catch (error, trace) {
      done.completeError(error, trace);
    } finally {
      input.remove();
    }
  }

  input
    ..addEventListener('change', ((web.Event _) => unawaited(read())).toJS)
    ..addEventListener(
      'cancel',
      ((web.Event _) {
        input.remove();
        done.complete(const []);
      }).toJS,
    );
  // Safari forgets an input that is not part of the page.
  web.document.body!.append(input);
  input.click();
  return done.future;
}

/// Hand the owner a file under its own name, the way this browser saves downloads.
void saveCopy(String name, Uint8List bytes, String contentType) {
  final address = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: contentType)));
  final link = web.HTMLAnchorElement()
    ..href = address
    ..download = name;
  web.document.body!.append(link);
  link
    ..click()
    ..remove();
  // Safari still reads it after the click.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(address));
}

/// Call [listener] whenever the browser gets a connection back. Returns a way to stop that.
void Function() onOnline(void Function() listener) {
  final handler = ((web.Event _) => listener()).toJS;
  web.window.addEventListener('online', handler);
  return () => web.window.removeEventListener('online', handler);
}

/// Do what the browser's Back button does. False when there is no browser to ask.
bool stepBack() {
  web.window.history.back();
  return true;
}

/// The origin that serves both this app and its API.
String get pageOrigin => web.window.location.origin;
