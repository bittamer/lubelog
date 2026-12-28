import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'auth_api.dart';
import 'auth_controller.dart';
import 'web_browser.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  // Flutter draws to a canvas. The semantics tree gives browser tests real roles to act on.
  SemanticsBinding.instance.ensureSemantics();
  final browser = WebBrowser();
  final controller = AuthController(
    AuthApi(http.Client(), browser.location),
    browser,
  )..start();
  runApp(AuthPrototypeApp(controller: controller));
}
