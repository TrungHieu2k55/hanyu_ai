import 'dart:convert';

import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response reply(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

void main() {
  testWidgets('an answered report is announced until the learner reads it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1000);
    addTearDown(tester.view.reset);
    String? closedAt;
    final client = MockClient(
      (request) async => switch (request.url.path) {
        '/v1/me' => reply({
          'id': 'me',
          'display_name': 'Học viên',
          'hsk_target': 1,
          'daily_minutes': 15,
          'sound_enabled': false,
          'terms_required': false,
        }),
        '/v1/reviews/queue' => reply({'due_count': 0}),
        '/v1/feedback' => reply({
          'items': [
            {
              'id': 'a',
              'message': 'Sai pinyin',
              'status': closedAt == null ? 'new' : 'resolved',
              'resolution_note': closedAt == null ? null : 'Đã sửa.',
              'created_at': '2026-12-20T05:00:00Z',
              'closed_at': closedAt,
            },
          ],
          'next_cursor': null,
        }),
        _ => reply({'code': 'UNAVAILABLE', 'message': 'Chưa tải được.'}, 503),
      },
    );
    addTearDown(client.close);
    Future<void> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          home: OnlineAccount(
            api: LearnerApi(
              origin: Uri.parse('https://api.example.test'),
              client: client,
              accessToken: () => 'token',
              refreshToken: (_) async => null,
            ),
            signOut: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label).last);
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    const news = 'Phản hồi của bạn đã có trả lời';
    final dot = find.bySemanticsLabel('Cá nhân, có tin mới');
    await open();
    expect(dot, findsNothing);

    closedAt = '2026-12-28T05:00:00Z';
    await open();
    expect(dot, findsOneWidget);
    await tap('Cá nhân');
    expect(find.text(news), findsOneWidget);
    await tap('Trợ giúp và phản hồi');
    expect(find.text('Đã sửa.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(news), findsNothing);

    await open();
    expect(dot, findsNothing, reason: 'Remembered after a restart');
    closedAt = '2026-12-29T05:00:00Z';
    await open();
    expect(dot, findsOneWidget, reason: 'A later reply is news again');
  });
}
