import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/hanyu_bootstrap.dart';
import 'app/online/online_startup.dart';
import 'core/theme/chinese_font.dart';

/// The online app alone. Its builds stay smaller than those of main.dart.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HanyuBootstrap(loadApp: _loadApp));
}

Future<Widget> _loadApp() async {
  final font = loadChineseFont();
  final app = await openOnlineApp();
  if (!kIsWeb) await font;
  return app;
}
