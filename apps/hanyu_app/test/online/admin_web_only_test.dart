import 'dart:convert';

import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/shared/widgets/learner_navigation_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets('an admin sees the admin entry on the web only', (tester) async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    final client = MockClient((request) async {
      final found = request.url.path == '/v1/me';
      final body = found
          ? {
              'id': 'demo-admin',
              'display_name': 'Quản trị viên',
              'hsk_target': 1,
              'version': 1,
              'daily_minutes': 15,
              'sound_enabled': false,
              'role': 'admin',
              'terms_required': false,
            }
          : {'code': 'NOT_FOUND', 'message': 'Chưa có dữ liệu.'};
      return http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        found ? 200 : 404,
      );
    });
    addTearDown(client.close);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        home: OnlineAccount(
          api: LearnerApi(
            origin: Uri.parse('https://api.example.test'),
            client: client,
            accessToken: () => 'fixture-token',
            refreshToken: (_) async => null,
          ),
          userId: 'demo-admin',
          signOut: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(LearnerNavigationBar),
        matching: find.text('Cá nhân'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Đăng xuất', skipOffstage: false), findsOneWidget);
    expect(
      find.text('Quản trị học liệu', skipOffstage: false),
      kIsWeb ? findsOneWidget : findsNothing,
    );
  });
}
