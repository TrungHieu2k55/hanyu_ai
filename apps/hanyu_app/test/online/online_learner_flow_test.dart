import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/app/online/online_app.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/shared/widgets/learner_web_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/tap_text.dart';

http.Response reply(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

void main() {
  test(
    '401 refresh retries the same write with the same operation key',
    () async {
      final tokens = <String?>[];
      final keys = <String?>[];
      final bodies = <String>[];
      final client = MockClient((request) async {
        tokens.add(request.headers['authorization']);
        keys.add(request.headers['idempotency-key']);
        bodies.add(utf8.decode(request.bodyBytes));
        expect(request.followRedirects, isFalse);
        return tokens.length == 1
            ? reply({'code': 'UNAUTHORIZED', 'message': 'Hết phiên'}, 401)
            : reply({'id': 'saved'}, 201);
      });
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'old',
        refreshToken: (rejected) async {
          expect(rejected, 'old');
          return 'new';
        },
      );
      expect(
        await api.write('/v1/learning-items', 'same-key', {'test': '中文'}),
        {'id': 'saved'},
      );
      expect(tokens, ['Bearer old', 'Bearer new']);
      expect(keys, ['same-key', 'same-key']);
      expect(bodies, hasLength(2));
      expect(bodies.first, bodies.last);
      expect(jsonDecode(bodies.last), {'test': '中文'});
    },
  );

  testWidgets(
    'online learner creates profile, searches, saves, reviews and reads progress',
    (tester) async {
      var profileExists = false;
      var saved = false;
      var reviewed = false;
      var paused = false;
      Json card({bool revealed = false}) => {
        'session_item_id': 'card',
        'position': 1,
        'state': reviewed ? 'reviewed' : 'pending',
        'hanzi': '你好',
        'pinyin': revealed ? 'nǐ hǎo' : null,
        'vietnamese': revealed ? 'xin chào' : null,
        'revealed_at': revealed ? '2026-11-26T00:00:00Z' : null,
        'illustration': {
          'media_id': 'review-image',
          'alt': 'Hai người chào nhau',
        },
        'schedule_version': 1,
        'example': revealed
            ? {'hanzi': '你好，老师！', 'vietnamese': 'Chào thầy!'}
            : null,
        'quality': reviewed ? 4 : null,
        'next_due_at': reviewed ? '2026-12-09T12:00:00Z' : null,
      };
      Json session({bool revealed = false}) => {
        'id': 'session',
        'version': paused ? 2 : 1,
        'status': reviewed ? 'completed' : (paused ? 'paused' : 'active'),
        'total': 1,
        'reviewed_count': reviewed ? 1 : 0,
        'skipped_count': 0,
        'cards': [card(revealed: revealed)],
      };
      final writes = <String>{};
      final client = MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer test-token');
        if (request.method != 'GET') {
          final key = request.headers['idempotency-key'];
          expect(key, isNotNull);
          expect(writes.add(key!), isTrue);
        }
        switch ((request.method, request.url.path)) {
          case ('GET', '/v1/me'):
            return profileExists
                ? reply({
                    'display_name': 'Học viên',
                    'hsk_target': 1,
                    'daily_minutes': 15,
                    'sound_enabled': false,
                    'terms_required': false,
                  })
                : reply({
                    'code': 'PROFILE_NOT_READY',
                    'message': 'Chưa có hồ sơ',
                  }, 404);
          case ('GET', '/v1/policies/current'):
            return reply({
              'terms_version': 'terms-v1',
              'training_policy_version': 'training-v1',
              'terms_markdown': 'Điều khoản',
              'privacy_markdown': 'Riêng tư',
              'training_markdown': 'Góp mẫu',
            });
          case ('POST', '/v1/me/bootstrap'):
            expect(jsonDecode(utf8.decode(request.bodyBytes)), {
              'display_name': 'Học viên',
              'terms_version': 'terms-v1',
              'training_policy_version': 'training-v1',
              'training_opt_in': false,
            });
            profileExists = true;
            return reply({'id': 'user'}, 201);
          case ('GET', '/v1/vocabulary'):
            final q = request.url.queryParameters['q'];
            return reply({
              'items': [
                if (q == '你好')
                  {
                    'entry_id': 'word',
                    'hanzi': '你好',
                    'pinyin': 'nǐ hǎo',
                    'vietnamese': 'xin chào',
                    'learning_item_id': saved ? 'saved' : null,
                  },
              ],
              'next_cursor': null,
            });
          case ('POST', '/v1/learning-items'):
            expect(jsonDecode(utf8.decode(request.bodyBytes)), {
              'source': {'kind': 'canonical', 'entry_id': 'word'},
            });
            saved = true;
            return reply({'id': 'saved'}, 201);
          case ('GET', '/v1/reviews/queue'):
            return reply({'due_count': saved && !reviewed ? 1 : 0});
          case ('POST', '/v1/reviews/sessions'):
            expect(saved, isTrue);
            return reply(session(), 201);
          case ('PATCH', '/v1/reviews/sessions/session'):
            final payload = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
            expect(payload['expected_version'], paused ? 2 : 1);
            paused = payload['status'] == 'paused';
            return reply(session());
          case ('GET', '/v1/learning-images/review-image'):
            return reply({
              'url': 'https://images.example.test/illustration.webp',
            });
          case ('POST', '/v1/reviews/session-items/card/reveal'):
            expect(request.bodyBytes, isEmpty);
            return reply(card(revealed: true));
          case ('POST', '/v1/reviews/session-items/card/ratings'):
            expect(jsonDecode(utf8.decode(request.bodyBytes)), {
              'quality': 4,
              'expected_schedule_version': 1,
            });
            reviewed = true;
            return reply({
              'session': session(revealed: true),
              'schedule': {'due_at': '2026-12-09T12:00:00Z'},
            }, 201);
          case ('GET', '/v1/dashboard'):
            return reply({
              'current_streak': 1,
              'saved_words': 1,
              'studied_words': 1,
              'review_count': 1,
            });
          default:
            fail('Unexpected request: ${request.method} ${request.url.path}');
        }
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'test-token',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          home: OnlineAccount(api: api, signOut: () async {}),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byType(TextField), 'Học viên');
      await tap('Tôi đã đọc và đồng ý điều khoản');
      expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile).first)
            .value,
        isTrue,
      );
      await tap('Tạo hồ sơ');
      expect(profileExists, isTrue);
      await tester.pumpAndSettle();
      expect(
        find.text('Tra từ điển'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join(' | '),
      );
      await tap('Tra từ điển');
      await tester.enterText(find.byType(TextField), '你好');
      final searchButton = find.byTooltip('Tìm từ');
      await tester.ensureVisible(searchButton);
      await tester.tap(searchButton);
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsWidgets);
      await tap('Lưu vào bộ ôn');
      expect(find.text('Đã lưu vào bộ ôn'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Ôn 1 từ đến hạn'), findsOneWidget);
      await tap('Ôn 1 từ đến hạn');
      await tap('Bắt đầu ôn');
      await tap('Tạm dừng');
      await tap('Tiếp tục phiên ôn');
      expect(find.text('nǐ hǎo'), findsNothing);
      expect(find.text('Nghe phát âm'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator).last,
            )
            .value,
        0,
      );
      expect(find.text('Hai người chào nhau'), findsNothing);
      await tap('Lật thẻ');
      expect(find.text('nǐ hǎo'), findsOneWidget);
      expect(find.text('xin chào'), findsOneWidget);
      expect(find.text('你好，老师！'), findsOneWidget);
      expect(find.text('Tải lại phiên'), findsNothing);
      expect(find.text('Hai người chào nhau'), findsOneWidget);
      await tap('Nhớ');
      await tap('Lưu đánh giá');
      expect(find.text('Nhớ 1 từ'), findsOneWidget);
      expect(find.text('Quên 0 từ'), findsOneWidget);
      expect(find.text('Lần ôn tới: 09/12/2026'), findsOneWidget);
      expect(find.text('Đã ôn 1/1 thẻ'), findsOneWidget);
      await tap('Tiến độ');
      expect(find.text('1 lượt đánh giá'), findsOneWidget);
      await tap('Học');
      expect(find.text('Học hôm nay'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tap('Tra từ điển');
      expect(find.widgetWithText(ChoiceChip, 'HSK 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'online uses the shared web navigation and keeps shortcuts in the workspace',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(768, 768);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: MockClient((request) async {
          if (request.url.path == '/v1/me') {
            return reply({
              'display_name': 'Học viên',
              'hsk_target': 1,
              'daily_minutes': 15,
              'sound_enabled': false,
              'terms_required': false,
            });
          }
          return reply({'items': [], 'next_cursor': null});
        }),
        accessToken: () => 'test-token',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learnerDark,
          home: OnlineAccount(api: api, signOut: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      final nav = find.byType(LearnerWebNavigation);
      expect(tester.widget<LearnerWebNavigation>(nav).compact, isTrue);
      expect(find.text('Học hôm nay'), findsOneWidget);

      tester.view.physicalSize = const Size(1366, 768);
      await tester.pumpAndSettle();
      expect(tester.widget<LearnerWebNavigation>(nav).compact, isFalse);
      await tester.tap(find.descendant(of: nav, matching: find.text('Tra từ')));
      await tester.pumpAndSettle();
      expect(tester.widget<LearnerWebNavigation>(nav).path, '/learn/words');
      expect(find.text('Học hôm nay'), findsNothing);

      await tester.tap(find.descendant(of: nav, matching: find.text('Học')));
      await tester.pumpAndSettle();
      expect(find.text('Học hôm nay'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('online guided lesson resumes and completes a saved AI turn', (
    tester,
  ) async {
    final previousPreferences = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() {
      SharedPreferencesAsyncPlatform.instance = previousPreferences;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    const sessionPath = '/v1/roleplay/sessions/greeting-session';
    const learnerText = '你好，我叫小明。';
    const aiText = '很高兴认识你。';
    var online = false;
    var sessionCount = 0;
    var committedTurn = false;
    var saved = false;
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: MockClient((request) async {
        final path = request.url.path;
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Json;
        switch (path) {
          case '/v1/me':
            return reply({
              'display_name': 'Học viên',
              'hsk_target': 1,
              'daily_minutes': 15,
              'sound_enabled': false,
              'terms_required': false,
            });
          case '/v1/roleplay/scenarios':
            if (!online) throw http.ClientException('fixture offline');
            return reply({
              'items': [
                {'id': 'greetings'},
              ],
            });
          case '/v1/roleplay/sessions':
            sessionCount++;
            expect(body, {'scenario_id': 'greetings', 'hsk_level': 1});
            return reply({'id': 'greeting-session'}, 201);
          case sessionPath:
            return reply({
              'status': 'active',
              'completed_turns': committedTurn ? 1 : 0,
              'version': committedTurn ? 2 : 1,
              'scenario': {
                'title': 'Gặp bạn mới',
                'learner_role': 'Người mới',
                'max_turns': 8,
                'opening': {
                  'hanzi': '你好！你叫什么名字？',
                  'pinyin': 'Nǐ hǎo! Nǐ jiào shénme míngzi?',
                  'vietnamese': 'Xin chào! Bạn tên gì?',
                },
              },
              'turns': [
                if (committedTurn)
                  {
                    'id': 'turn-1',
                    'transcript': learnerText,
                    'reply_hanzi': aiText,
                    'reply_pinyin': 'Hěn gāoxìng rènshi nǐ.',
                    'reply_vietnamese': 'Rất vui được gặp bạn.',
                    'text_version': 1,
                  },
              ],
            });
          case '$sessionPath/drafts':
            expect(body, {'text': learnerText});
            return reply({
              'id': 'draft-1',
              'status': 'draft',
              'version': 1,
              'manual_text': learnerText,
            }, 201);
          case '$sessionPath/drafts/draft-1/confirm':
            expect(body, {'expected_version': 1, 'text': learnerText});
            return reply({
              'id': 'draft-1',
              'status': 'confirmed',
              'version': 2,
              'confirmed_text': learnerText,
            });
          case '$sessionPath/turn-jobs':
            expect(body, {'draft_id': 'draft-1', 'expected_draft_version': 2});
            return reply({'job_id': 'greeting-turn'}, 202);
          case '/v1/jobs/greeting-turn':
            committedTurn = true;
            return reply({
              'job_id': 'greeting-turn',
              'status': 'completed',
              'kind': 'turn',
              'target': {'turn_id': 'turn-1'},
            });
          case '/v1/vocabulary':
            if (request.url.queryParameters['q'] != '你好') {
              return reply({'items': []});
            }
            return reply({
              'items': [
                {'entry_id': 'hello', 'hanzi': '你好', 'pinyin': 'nǐ hǎo'},
              ],
            });
          case '/v1/learning-items':
            expect(body, {
              'source': {'kind': 'canonical', 'entry_id': 'hello'},
            });
            saved = true;
            return reply({'id': 'review-hello'}, 201);
          case '/v1/reviews/queue':
            return reply({'due_count': saved ? 1 : 0});
          default:
            expect(path, '/v1/study/vocabulary-path');
            return reply({'items': []});
        }
      }),
      accessToken: () => 'test-token',
      refreshToken: (_) async => null,
    );

    Future<void> launch() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.learnerDark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: OnlineAccount(
              api: api,
              userId: 'greeting-learner',
              signOut: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await launch();
    expect(find.text('Học hôm nay'), findsOneWidget);
    await tapText(tester, 'Bắt đầu bài Chào hỏi');
    for (var index = 0; index < 4; index++) {
      await tapText(tester, 'Từ tiếp theo');
    }
    await tapText(tester, 'Sang phần nghe');
    await tapText(tester, 'Tiểu Minh');
    await tapText(tester, 'Xác nhận đáp án');
    await launch();
    await tapText(tester, 'Học tiếp bài Chào hỏi');
    expect(find.text('Chính xác'), findsOneWidget);
    await tapText(tester, 'Câu tiếp theo');
    await tapText(tester, 'Nói lời tạm biệt');
    await tapText(tester, 'Xác nhận đáp án');
    await tapText(tester, 'Sang phần nói');
    await tapText(tester, 'Bỏ qua phần nói lại');

    await tapText(tester, 'Thực hành với AI');
    expect(find.textContaining('Chưa kết nối được hội thoại'), findsOneWidget);
    online = true;
    await tapText(tester, 'Thực hành với AI');
    expect(find.text('Vai của bạn: Người mới'), findsOneWidget);
    expect(find.text('Đã hoàn thành 0/8 lượt'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Đã thực hành với AI'), findsNothing);

    await tapText(tester, 'Mở lại hội thoại AI');
    await tapText(tester, 'Nhập chữ');
    await tester.enterText(find.byType(TextField), learnerText);
    await tapText(tester, 'Gửi câu trả lời');
    expect(find.text(aiText), findsOneWidget);
    expect(find.text('Vai của bạn: Người mới'), findsOneWidget);
    expect(find.text('Đã hoàn thành 1/8 lượt'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(sessionCount, 1);
    expect(find.text('Tự giới thiệu'), findsOneWidget);
    await tapText(tester, 'Bỏ qua tự giới thiệu');
    expect(find.text('Đã thực hành với AI'), findsOneWidget);
    expect(find.text('Nghe hiểu · 2/2 câu đúng'), findsOneWidget);
    await tapText(tester, '你好 · nǐ hǎo');
    await tapText(tester, 'Lưu vào bộ ôn');
    expect(saved, isTrue);
    expect(tester.takeException(), isNull);
  });
}
