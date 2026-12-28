import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/profile/online/online_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response reply(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

Json report(String id, String message, {String status = 'new', String? note}) =>
    {
      'id': id,
      'message': message,
      'status': status,
      'resolution_note': note,
      'created_at': '2026-12-20T05:00:00Z',
    };

void main() {
  final sent = <Json>[];
  var offline = false;

  Future<void> open(WidgetTester tester, {String? targetId}) async {
    sent.clear();
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/feedback');
      if (offline) throw http.ClientException('offline');
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Json;
        sent.add(body);
        return reply(report('new', body['message'] as String), 201);
      }
      return request.url.queryParameters['cursor'] == 'older'
          ? reply({
              'items': [report('c', 'Phản hồi cũ', status: 'no_change')],
              'next_cursor': null,
            })
          : reply({
              'items': [
                report('a', 'Loa không kêu', status: 'reviewing'),
                report('b', 'Sai pinyin', status: 'resolved', note: 'Đã sửa.'),
              ],
              'next_cursor': 'older',
            });
    });
    addTearDown(client.close);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1300);
    addTearDown(tester.view.reset);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'token',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(),
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: OnlineFeedback(
                      api: api,
                      targetKind: targetId == null ? null : 'vocabulary',
                      targetId: targetId,
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('Mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  final send = find.widgetWithText(FilledButton, 'Gửi phản hồi');

  testWidgets('feedback carries its topic and joins the list', (tester) async {
    await open(tester);
    expect(find.text('Đang xem'), findsOneWidget);
    expect(find.text('Đã xử lý'), findsOneWidget);
    expect(find.text('Đã sửa.'), findsOneWidget);
    expect(find.text('0/4000'), findsNothing);
    await tap(tester, find.text('Đổi mục tiêu HSK ở đâu?'));
    expect(find.textContaining('chọn cấp HSK'), findsOneWidget);

    await tap(tester, find.widgetWithText(ChoiceChip, 'Góp ý'));
    await tester.enterText(find.byType(TextField), ' Thêm bài nghe ');
    await tester.pumpAndSettle();
    await tap(tester, send);
    expect(sent.single, {
      'kind': 'support',
      'message': '[Góp ý] Thêm bài nghe',
    });
    expect(find.textContaining('Đã gửi, cảm ơn bạn.'), findsOneWidget);
    expect(find.text('[Góp ý] Thêm bài nghe'), findsOneWidget);
    expect(find.text('Loa không kêu'), findsOneWidget);

    await tap(tester, find.text('Xem phản hồi cũ hơn'));
    expect(find.text('Phản hồi cũ'), findsOneWidget);
    expect(find.text('Xem phản hồi cũ hơn'), findsNothing);
  });

  testWidgets('the list of sent feedback can be loaded again', (tester) async {
    offline = true;
    await open(tester);
    expect(find.text('Loa không kêu'), findsNothing);
    offline = false;
    await tap(tester, find.text('Thử lại'));
    expect(tester.takeException(), isNull);
    expect(find.text('Loa không kêu'), findsOneWidget);
  });

  testWidgets('a word report has no help and asks before leaving', (
    tester,
  ) async {
    await open(tester, targetId: 'word');
    expect(find.text('Câu hỏi hay gặp'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    await tester.enterText(find.byType(TextField), 'Sai nghĩa');
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Ở lại'));
    await tap(tester, send);
    expect(sent.single, {
      'kind': 'content',
      'target_kind': 'vocabulary',
      'target_id': 'word',
      'message': 'Sai nghĩa',
    });
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Mở'), findsOneWidget);
  });
}
