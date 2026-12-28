import 'package:flutter/widgets.dart';

import 'fixtures.dart';
import 'platform_stub.dart' if (dart.library.js_interop) 'platform_web.dart' as platform;

enum Mode { system, light, dark }

enum Data { full, sparse, failed }

enum Place { home, history, care, stats }

/// Everything the prototype can change. Appearance is remembered per device.
class ProtoState extends ChangeNotifier {
  ProtoState([Map<String, String>? options]) {
    final o = options ?? platform.launchOptions();
    mode = _pick(Mode.values, o['theme'] ?? platform.readSetting('theme')) ?? Mode.system;
    reduceMotion = (o['motion'] ?? platform.readSetting('motion')) == 'reduced';
    data = _pick(Data.values, o['data']) ?? Data.full;
    vehicle = _defaultVehicle;
    final i = garage.vehicles.indexWhere((v) => v.name.toLowerCase().startsWith(o['vehicle'] ?? '?'));
    if (i >= 0) vehicle = i;
  }

  late Mode mode;
  late bool reduceMotion;
  late Data data;
  int? vehicle;
  int month = 5;
  Place place = Place.home;

  static T? _pick<T extends Enum>(List<T> values, String? name) => values.where((v) => v.name == name).firstOrNull;

  Garage get garage => data == Data.sparse ? sparseGarage : fullGarage;

  /// One active vehicle opens its dashboard. Two or more open the overview.
  int? get _defaultVehicle => garage.vehicles.length == 1 ? 0 : null;

  bool get atRoot => place == Place.home && vehicle == _defaultVehicle;

  void _set(VoidCallback f) {
    f();
    notifyListeners();
  }

  void setMode(Mode v) {
    platform.writeSetting('theme', v.name);
    _set(() => mode = v);
  }

  void setReduceMotion(bool v) {
    platform.writeSetting('motion', v ? 'reduced' : 'system');
    _set(() => reduceMotion = v);
  }

  void setData(Data v) => _set(() {
    data = v;
    vehicle = _defaultVehicle;
    month = 5;
    place = Place.home;
  });

  /// Keeps the current destination, as the selector does in the product rules.
  void setVehicle(int? v) => _set(() {
    vehicle = v;
    month = 5;
  });

  void setMonth(int v) => _set(() => month = v);
  void setPlace(Place v) => _set(() => place = v);

  /// Browser Back returns to Home, then to the default dashboard.
  void back() => _set(() => place == Place.home ? vehicle = _defaultVehicle : place = Place.home);
}
