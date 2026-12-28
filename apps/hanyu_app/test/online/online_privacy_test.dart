import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/profile/online/online_privacy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<http.Request> writes;
  late bool failWrites;
  late String consentVersion;

  Future<void> open(WidgetTester tester, {bool dark = false}) async {
    http.Response reply(Json data, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), status);
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        writes.add(request);
        if (failWrites) {
          return reply({
            'code': 'TEMPORARY',
            'message': 'Mạng gián đoạn.',
          }, 503);
        }
      }
      return switch ((request.method, request.url.path)) {
        ('GET', '/v1/policies/current') => reply({
          'training_policy_version': 'v2',
          'terms_markdown': '# Tiêu đề\n\nNội dung điều khoản.',
          'privacy_markdown': 'Riêng tư',
          'training_markdown': 'Góp mẫu',
        }),
        ('GET', '/v1/me/consents') => reply({
          'items': [
            {
              'purpose': 'training_handwriting',
              'granted': true,
              'policy_version': consentVersion,
            },
          ],
        }),
        ('POST', '/v1/me/consents') => reply({}, 201),
        ('POST', '/v1/account-deletions') => reply({
          'receipt_token': 'ma-bien-nhan',
          'receipt_expires_at': '2027-01-20T05:00:00+00:00',
        }, 202),
        _ => reply({'code': 'NOT_FOUND', 'message': 'Không có'}, 404),
      };
    });
    addTearDown(client.close);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        darkTheme: AppTheme.learnerDark,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(dark ? 1.5 : 1)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: OnlinePrivacy(
              api: LearnerApi(
                origin: Uri.parse('https://api.example.test'),
                client: client,
                accessToken: () => 'token',
                refreshToken: (_) async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    writes = [];
    failWrites = false;
    consentVersion = 'v2';
  });

  bool shared(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  testWidgets('sample sharing is a switch that retries the same request', (
    tester,
  ) async {
    await open(tester);
    expect(shared(tester), isTrue);

    failWrites = true;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(shared(tester), isTrue);
    expect(find.textContaining('gián đoạn'), findsOneWidget);

    failWrites = false;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(shared(tester), isFalse);
    expect(find.textContaining('gián đoạn'), findsNothing);
    expect(jsonDecode(writes.last.body), {
      'purpose': 'training_handwriting',
      'policy_version': 'v2',
      'granted': false,
    });
    expect(
      writes.map((it) => it.headers['idempotency-key']).toSet(),
      hasLength(1),
    );
  });

  testWidgets('consent to an older policy counts as off', (tester) async {
    consentVersion = 'v1';
    await open(tester);
    expect(shared(tester), isFalse);
  });

  testWidgets('policy headings are shown without markdown signs', (
    tester,
  ) async {
    await open(tester, dark: true);
    await tester.tap(find.text('Điều khoản sử dụng'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nội dung điều khoản.'), findsOneWidget);
    expect(find.textContaining('#'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account deletion needs a confirmation and gives a receipt', (
    tester,
  ) async {
    await open(tester);
    await tester.ensureVisible(find.text('Yêu cầu xóa tài khoản'));
    await tester.tap(find.text('Yêu cầu xóa tài khoản'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Gửi yêu cầu xóa');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('ma-bien-nhan'), findsWidgets);
    expect(find.text('Hết hạn: 20/01/2027'), findsOneWidget);
  });
}
