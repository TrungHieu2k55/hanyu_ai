import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/profile/online/online_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Json account() => {
    'display_name': 'Hiu',
    'hsk_target': 4,
    'daily_minutes': 15,
    'sound_enabled': true,
    'version': 2,
  };

  Future<void> open(
    WidgetTester tester,
    Future<Json> Function(http.Request) server, {
    ValueChanged<Json>? onUpdated,
  }) async {
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/me');
      final body = await server(request);
      return http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        body.containsKey('code') ? 409 : 200,
      );
    });
    addTearDown(client.close);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineProfile(
              profile: account(),
              api: LearnerApi(
                origin: Uri.parse('https://api.example.test'),
                client: client,
                accessToken: () => 'token',
                refreshToken: (_) async => null,
              ),
              onUpdated: onUpdated ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sửa hồ sơ và âm thanh'));
    await tester.pumpAndSettle();
  }

  final save = find.widgetWithText(FilledButton, 'Lưu hồ sơ');
  bool canSave(WidgetTester tester) =>
      tester.widget<FilledButton>(save).onPressed != null;
  bool selected(WidgetTester tester, int hsk) => tester
      .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'HSK $hsk'))
      .selected;
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('profile saves only what changed', (tester) async {
    Json? updated;
    await open(tester, (request) async {
      if (request.method == 'GET') return account();
      expect(jsonDecode(request.body), {
        'expected_version': 2,
        'hsk_target': 6,
      });
      return {...account(), 'hsk_target': 6, 'version': 3};
    }, onUpdated: (value) => updated = value);

    expect(find.text('Số phút học mỗi ngày'), findsNothing);
    expect(find.text('3/80'), findsNothing);
    expect(find.text('Nghe thử'), findsOneWidget);
    expect(selected(tester, 4), isTrue);
    expect(canSave(tester), isFalse, reason: 'Nothing changed yet');

    await tester.enterText(find.byType(TextField), '  ');
    await tester.pumpAndSettle();
    expect(find.text('Nhập tên hiển thị.'), findsOneWidget);
    expect(canSave(tester), isFalse);
    await tester.enterText(find.byType(TextField), 'Hiu');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tap(tester, find.text('HSK 6').last);
    expect(canSave(tester), isTrue);
    await tap(tester, save);
    expect(updated?['hsk_target'], 6);
    expect(find.text('Đã lưu trên tài khoản.'), findsOneWidget);
    expect(canSave(tester), isFalse);
    await tap(tester, find.byType(Switch));
    expect(find.text('Đã lưu trên tài khoản.'), findsNothing);
    expect(find.text('Nghe thử'), findsNothing);
  });

  testWidgets('an edit from another device does not block saving', (
    tester,
  ) async {
    var latest = account();
    await open(tester, (request) async {
      if (request.method == 'GET') return latest;
      final body = jsonDecode(request.body) as Json;
      if (body['expected_version'] != latest['version']) {
        return {'code': 'STALE_VERSION', 'message': 'Hồ sơ đã thay đổi.'};
      }
      return latest = {
        ...latest,
        ...body..remove('expected_version'),
        'version': 4,
      };
    });
    latest = {...account(), 'display_name': 'Tên mới', 'version': 3};
    await tap(tester, find.text('HSK 2'));
    await tap(tester, save);
    expect(find.textContaining('vừa đổi ở nơi khác'), findsOneWidget);
    expect(find.text('Tên mới'), findsOneWidget);
    expect(selected(tester, 2), isTrue);
    await tap(tester, save);
    expect(find.text('Đã lưu trên tài khoản.'), findsOneWidget);
    expect(latest['display_name'], 'Tên mới');
    expect(latest['hsk_target'], 2);
  });

  testWidgets('leaving with unsaved edits asks first', (tester) async {
    await open(tester, (_) async => account());
    await tap(tester, find.text('HSK 2'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Ở lại'));
    expect(selected(tester, 2), isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Bỏ thay đổi và rời'));
    expect(save, findsNothing);
  });
}
