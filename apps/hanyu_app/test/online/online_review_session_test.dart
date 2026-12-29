import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/review/online/online_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response reply(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

const words = [
  ('按时', 'ànshí', 'đúng giờ', '请按时吃药。', 'Hãy uống thuốc đúng giờ.'),
  ('朋友', 'péngyou', 'bạn bè', '他是我的朋友。', 'Anh ấy là bạn của tôi.'),
];

/// Two due cards kept in memory. [staleRating] refuses the first rating.
class ReviewServer {
  ReviewServer({this.staleRating = false});
  bool staleRating;
  final flipped = <int>{};
  final ratings = <int, int>{};

  Json card(int i) {
    final (hanzi, pinyin, vietnamese, example, translation) = words[i];
    return {
      'session_item_id': '$i',
      'position': i + 1,
      'state': ratings.containsKey(i) ? 'reviewed' : 'pending',
      'hanzi': hanzi,
      'pinyin': pinyin,
      'vietnamese': vietnamese,
      'note': null,
      'illustration': null,
      'revealed_at': flipped.contains(i) ? '2026-12-28T00:00:00Z' : null,
      'schedule_version': 1,
      'example': flipped.contains(i)
          ? {'hanzi': example, 'vietnamese': translation}
          : null,
      'rating_days': flipped.contains(i) && !ratings.containsKey(i)
          ? {'0': 1, '3': 7, '4': 15, '5': 600}
          : null,
      'quality': ratings[i],
      'next_due_at': switch (ratings[i]) {
        null => null,
        0 => '2026-12-29T05:00:00Z',
        _ => '2027-01-03T05:00:00Z',
      },
    };
  }

  Json get session => {
    'id': 'session',
    'version': 1 + ratings.length,
    'status': ratings.length == words.length ? 'completed' : 'active',
    'total': words.length,
    'reviewed_count': ratings.length,
    'skipped_count': 0,
    'cards': [for (var i = 0; i < words.length; i++) card(i)],
  };

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (path == '/v1/reviews/queue') {
      return reply({'due_count': words.length - ratings.length});
    }
    if (path == '/v1/reviews/sessions') return reply(session, 201);
    final id = int.parse(request.url.pathSegments[3]);
    if (path.endsWith('/reveal')) {
      flipped.add(id);
      return reply(card(id));
    }
    if (staleRating) {
      staleRating = false;
      return reply({
        'code': 'STALE_REVIEW',
        'message': 'Lịch ôn đã thay đổi. Hãy tải lại phiên.',
      }, 409);
    }
    ratings[id] = (jsonDecode(request.body) as Json)['quality'] as int;
    return reply({
      'session': session,
      'schedule': {'due_at': card(id)['next_due_at']},
    }, 201);
  }
}

void main() {
  Future<void> open(WidgetTester tester, ReviewServer server) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.learner,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: OnlineReview(
              soundEnabled: true,
              api: LearnerApi(
                origin: Uri.parse('https://api.example.test'),
                client: MockClient(server.handle),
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

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  double progress(WidgetTester tester) => tester
      .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
      .value!;

  testWidgets('forgotten words come back before the summary', (tester) async {
    final server = ReviewServer();
    await open(tester, server);
    await tap(tester, 'Bắt đầu ôn');
    expect(progress(tester), 0);
    await tap(tester, 'Lật thẻ');
    expect(find.text('请按时吃药。'), findsOneWidget);
    for (final wait in ['1 ngày', '7 ngày', '15 ngày', '20 tháng']) {
      expect(find.text(wait), findsOneWidget);
    }
    expect(find.widgetWithText(TextButton, 'Tạm dừng'), findsOneWidget);
    await tap(tester, 'Quên');
    expect(progress(tester), .5);
    await tap(tester, 'Lật thẻ');
    await tap(tester, 'Nhớ');

    expect(find.text('Luyện lại từ vừa quên'), findsOneWidget);
    expect(find.text('朋友'), findsNothing);
    await tap(tester, 'Lật thẻ');
    await tap(tester, 'Chưa nhớ');
    expect(find.text('按时'), findsOneWidget);
    await tap(tester, 'Lật thẻ');
    await tap(tester, 'Đã nhớ');

    expect(server.ratings, {0: 0, 1: 4}, reason: 'Practice is not rated');
    expect(find.text('Đã ôn 2/2 thẻ'), findsOneWidget);
    expect(find.text('Nhớ 1 từ'), findsOneWidget);
    expect(find.text('Quên 1 từ: 按时'), findsOneWidget);
    expect(find.text('Lần ôn tới: 29/12/2026'), findsOneWidget);
    await tap(tester, 'Về lịch ôn');
    expect(find.text('Chưa có từ đến hạn'), findsOneWidget);
  });

  testWidgets('reload is offered only when the session is out of date', (
    tester,
  ) async {
    await open(tester, ReviewServer(staleRating: true));
    await tap(tester, 'Bắt đầu ôn');
    expect(find.text('Tải lại phiên'), findsNothing);
    await tap(tester, 'Lật thẻ');
    await tap(tester, 'Nhớ');
    await tap(tester, 'Tải lại phiên');
    expect(find.text('2 từ đến hạn'), findsOneWidget);
  });
}
