import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/profile/online/online_profile.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('profile groups fit a narrow screen and a desktop viewport', (
    tester,
  ) async {
    final client = MockClient((_) async => http.Response('{}', 404));
    addTearDown(client.close);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => null,
      refreshToken: (_) async => null,
    );
    for (final size in [const Size(360, 720), const Size(1366, 768)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          darkTheme: AppTheme.learnerDark,
          themeMode: size.width < 400 ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: OnlineProfile(
                api: api,
                profile: {
                  'display_name':
                      'Tên người học rất dài để kiểm tra xuống dòng',
                  'hsk_target': 6,
                  'daily_minutes': 30,
                },
                onUpdated: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('HSK 6'), findsOneWidget);
      expect(find.textContaining('phút'), findsNothing);
      for (final label in [
        'Sửa hồ sơ và âm thanh',
        'Mục tiêu từ mới',
        'Giao diện',
        'Quyền riêng tư',
        'Trợ giúp và phản hồi',
      ]) {
        final action = find.widgetWithText(ListTile, label);
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });
}
