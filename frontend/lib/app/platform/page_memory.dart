import 'dart:typed_data';

/// What a browser would have kept. Tests clear and inspect these.
final savedPreferences = <String, String>{};
final openedLinks = <String>[];
final visitedPages = <String>[];
void Function()? browserBack;

/// Who wants to know when the browser comes back online.
final onlineListeners = <void Function()>{};

/// What the owner picks the next time a photo is asked for. Null when they cancel.
Uint8List? nextPhoto;

typedef PickedFile = ({String name, int size, Uint8List? bytes});

/// What the owner picks the next time files are asked for, and whether the camera was.
List<PickedFile> nextFiles = const [];
final pickedWithCamera = <bool>[];
bool canTakePhoto = true;
final savedCopies = <String, Uint8List>{};

String? readPreference(String name) => savedPreferences[name];
void savePreference(String name, String value) => savedPreferences[name] = value;
void forgetPreference(String name) => savedPreferences.remove(name);

/// Where the browser thinks it is, and what it answers about keeping storage.
String? timeZone;
bool? storageKept;
int storageRequests = 0;

Future<bool?> keepsStorage({required bool ask}) async {
  if (ask) storageRequests++;
  return storageKept;
}

void paintPage({required bool light, required String language}) {}
void usePathUrls() {}
void openLink(String url) => openedLinks.add(url);
void visitPage(String url) => visitedPages.add(url);
void replacePage(String url) => visitedPages.add(url);

Future<({int size, Uint8List? bytes})?> pickPhoto({required int maxBytes}) async {
  final photo = nextPhoto;
  if (photo == null) return null;
  return (size: photo.length, bytes: photo.length > maxBytes ? null : photo);
}

Future<List<PickedFile>> pickFiles({required int maxBytes, required bool camera}) async {
  pickedWithCamera.add(camera);
  return [
    for (final file in nextFiles) (name: file.name, size: file.size, bytes: file.size > maxBytes ? null : file.bytes),
  ];
}

void saveCopy(String name, Uint8List bytes, String contentType) => savedCopies[name] = bytes;

void Function() onOnline(void Function() listener) {
  onlineListeners.add(listener);
  return () => onlineListeners.remove(listener);
}

bool stepBack() {
  browserBack?.call();
  return browserBack != null;
}

/// The origin that serves both this app and its API.
String get pageOrigin => 'http://localhost';
