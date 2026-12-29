import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_appearance.dart';
import '../../features/auth/online/online_auth.dart';
import '../hanyu_bootstrap.dart';
import 'online_app.dart';

/// Signs in to the configured server and opens the online app.
Future<Widget> openOnlineApp() async {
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
