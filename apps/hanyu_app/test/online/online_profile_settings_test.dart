import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/profile/online/online_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('profile explains invalid minutes and saves an HSK 6 target', (
    tester,
  ) async {
    final profile = <String, dynamic>{
      'display_name': 'Hiu',
      'hsk_target': 4,
      'daily_minutes': 15,
      'sound_enabled': true,
      'version': 2,
    };
    Json? saved;
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/me');
      Json response = profile;
      if (request.method == 'PATCH') {
        final fields = jsonDecode(request.body) as Json;
        expect(fields['hsk_target'], 6);
        expect(fields['daily_minutes'], 25);
        expect(fields['expected_version'], 2);
        response = {...profile, ...fields, 'version': 3};
      } else {
        expect(request.method, 'GET');
      }
      return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
    });
    addTearDown(client.close);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineProfile(
              profile: profile,
              api: LearnerApi(
                origin: Uri.parse('https://api.example.test'),
                client: client,
                accessToken: () => 'token',
                refreshToken: (_) async => null,
              ),
              onUpdated: (value) => saved = value,
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    await tester.tap(find.text('Sửa hồ sơ và âm thanh'));
    await tester.pumpAndSettle();
    expect(find.text('Từ 5 đến 120 phút.'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'HSK 4'))
          .selected,
      isTrue,
    );
    final minutes = find.widgetWithText(TextField, 'Số phút học mỗi ngày');
    final save = find.widgetWithText(FilledButton, 'Lưu hồ sơ');
    await tester.enterText(minutes, '121');
    await tester.pumpAndSettle();
    expect(find.text('Nhập số nguyên từ 5 đến 120.'), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(minutes, '25');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final hsk6 = find.widgetWithText(ChoiceChip, 'HSK 6');
    await tester.ensureVisible(hsk6);
    await tester.tap(hsk6);
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved?['hsk_target'], 6);
    expect(find.text('Đã lưu trên tài khoản.'), findsOneWidget);
  });
}
