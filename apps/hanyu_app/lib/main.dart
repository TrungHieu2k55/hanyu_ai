import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'app/hanyu_bootstrap.dart';
import 'app/local/local_app.dart';
import 'app/online/online_app.dart';
import 'features/auth/online/online_auth.dart';
import 'core/theme/app_appearance.dart';
import 'core/theme/chinese_font.dart';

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

Future<Widget> _openApp() async {
  const mode = String.fromEnvironment('APP_MODE', defaultValue: 'local');
  if (mode == 'online') {
    final configuration = OnlineConfiguration.fromEnvironment();
    if (configuration == null) {
      return const StartupScreen(
        message: 'Chế độ trực tuyến chưa có cấu hình máy chủ hợp lệ.',
      );
    }

    final appearance = AppearanceController.restore();
    try {
      await Supabase.initialize(
        url: configuration.supabase.toString(),
        publishableKey: configuration.publishableKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
    } catch (_) {
      // Supabase can mark its client initialized before auth storage is ready.
      try {
        final supabase = Supabase.instance;
        if (supabase.isInitialized) await supabase.dispose();
      } on AssertionError {
        // Initialization failed before the client was created.
      }
      rethrow;
    }

    return AppAppearance(
      controller: await appearance,
      child: OnlineApp(
        configuration: configuration,
        auth: OnlineAuth(Supabase.instance.client.auth, configuration.redirect),
      ),
    );
  }

  return AppAppearance(
    controller: await AppearanceController.restore(),
    child: mode == 'preview'
        ? const HanyuApp()
        : const ProviderScope(child: LocalHanyuApp()),
  );
}
