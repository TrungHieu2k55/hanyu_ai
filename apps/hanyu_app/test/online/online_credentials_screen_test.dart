import 'package:doanchuyennganh2/features/auth/online/online_auth.dart';
import 'package:doanchuyennganh2/features/auth/online/online_credentials_screen.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('auth actions remain reachable on a narrow screen', (
    tester,
  ) async {
    final client = GoTrueClient(
      url: 'https://example.test/auth/v1',
      autoRefreshToken: false,
    );
    addTearDown(client.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        darkTheme: AppTheme.learnerDark,
        themeMode: ThemeMode.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: OnlineCredentialsScreen(
          auth: OnlineAuth(client, mobileAuthCallback),
          recovering: false,
          authNotice: null,
          onRecovered: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();

    expect(find.text('Tra cứu biên nhận xóa'), findsNothing);
    final submit = find.widgetWithText(FilledButton, 'Đăng nhập');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Nhập email hợp lệ.'), findsOneWidget);
    expect(find.text('Nhập mật khẩu.'), findsOneWidget);

    final register = find.widgetWithText(OutlinedButton, 'Tạo tài khoản');
    await tester.ensureVisible(register);
    await tester.pumpAndSettle();
    await tester.tap(register);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Đăng ký'), findsOneWidget);

    expect(find.text('Tra cứu biên nhận xóa'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
