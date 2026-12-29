import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'app/hanyu_bootstrap.dart';
import 'app/local/local_app.dart';
import 'app/online/online_startup.dart';
import 'core/theme/app_appearance.dart';
import 'core/theme/chinese_font.dart';

/// Opens any mode, chosen by APP_MODE. Online builds use main_online.dart, which
/// leaves the offline app and its database out.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HanyuBootstrap(loadApp: _loadApp));
}

Future<Widget> _loadApp() async {
  final font = loadChineseFont();
  final app = await _openApp();
  if (!kIsWeb) await font;
  return app;
}

const _mode = String.fromEnvironment('APP_MODE', defaultValue: 'local');
const _online = _mode == 'online';
const _preview = _mode == 'preview';

Future<Widget> _openApp() async {
  if (_online) return openOnlineApp();

  return AppAppearance(
    controller: await AppearanceController.restore(),
    child: _preview
        ? const HanyuApp()
        : const ProviderScope(child: LocalHanyuApp()),
  );
}
