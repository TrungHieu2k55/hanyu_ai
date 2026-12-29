import 'dart:async';
import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/exam/online/offline_attempt_queue.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin.dart';
import 'package:doanchuyennganh2/features/exam/online/online_exams.dart';
import 'package:doanchuyennganh2/features/vocabulary/online/online_vocabulary.dart';
import 'package:doanchuyennganh2/features/admin/domain/content_payload.dart';
import 'package:doanchuyennganh2/features/roleplay/online/online_roleplay.dart';
import 'package:doanchuyennganh2/features/vocabulary/online/online_saved_words.dart';
import 'package:doanchuyennganh2/features/extended_learning/online/online_study.dart';
import 'package:doanchuyennganh2/shared/widgets/async_commit_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryPreferences implements SharedPreferencesAsync {
  final values = <String, Object>{};

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<Set<String>> getKeys({Set<String>? allowList}) async =>
      values.keys.where((k) => allowList?.contains(k) ?? true).toSet();
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      (values[key] as List<String>?)?.toList();
  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('creating a personal word refreshes the active saved list', (
    tester,
  ) async {
    var created = false;
    var activeReads = 0;
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/learning-items');
      if (request.method == 'POST') {
        created = true;
        return http.Response('{"id":"personal-word"}', 201);
      }
      final active = request.url.queryParameters['status'] == 'active';
      if (active) activeReads++;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'items': [
              if (created && active)
                {'id': 'personal-word', 'hanzi': '自己', 'pinyin': 'zìjǐ'},
            ],
          }),
        ),
        200,
      );
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OnlineSavedWords(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đã bỏ lưu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm từ riêng'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '自己');
    await tester.pumpAndSettle();
    final save = find.text('Lưu từ riêng');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('自己 · zìjǐ'), findsOneWidget);
    expect(activeReads, 2);
  });

  testWidgets('offline lesson respects saved sound and shows synced feedback', (
    tester,
  ) async {
    final storage = MemoryPreferences();
    storage.values['hanyu.online.owner.study.sound'] = false;
    final lesson = {
      'id': 'lesson',
      'title': 'Chính tả mẫu',
      'kind': 'dictation',
      'revision': 1,
      'explanation': 'Luyện nghe',
      'exercise': {'prompt': 'Viết chữ nghe được', 'audio_text': '你好'},
    };
    await storage.setString(
      'hanyu.online.owner.pack.1',
      jsonEncode({
        'items': [lesson],
      }),
    );
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/study/lessons/lesson/attempts');
      return http.Response.bytes(
        utf8.encode(jsonEncode({'correct': true, 'feedback': 'Chính xác!'})),
        200,
      );
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OnlineOffline(api: api, userId: 'owner', storage: storage),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Mở gói đã tải HSK 1'));
    await tap(find.text('Chính tả mẫu'));
    await tap(find.byTooltip('Nghe bài học'));
    expect(
      find.text('Bật Âm thanh bài học trong Cá nhân → Sửa hồ sơ và âm thanh.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), '你好');
    await tester.pump();
    await tap(find.text('Lưu lượt học offline'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Đồng bộ lượt học'));
    await tap(find.text('Kết quả đã đồng bộ (1)'));
    expect(find.text('Chính tả mẫu'), findsOneWidget);
    expect(find.text('Đúng\nChính xác!'), findsOneWidget);
  });

  testWidgets(
    'removing a downloaded pack preserves its pending study attempts',
    (tester) async {
      final storage = MemoryPreferences();
      await storage.setString('hanyu.online.owner.pack.1', '{"items":[]}');
      final queue = OfflineAttemptQueue(storage, 'owner');
      await queue.enqueue(
        const QueuedStudyAttempt('try', 'lesson', {'revision': 1}),
      );
      final client = MockClient(
        (request) async => fail('Removal must work offline'),
      );
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineOffline(api: api, userId: 'owner', storage: storage),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gỡ gói'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(find.text('Mở gói đã tải HSK 1'), findsNothing);
      expect(find.text('1 lượt học chờ đồng bộ'), findsOneWidget);
      expect((await queue.pending()).single.id, 'try');
    },
  );

  testWidgets('vocabulary waits for IME composition and clears the query', (
    tester,
  ) async {
    final queries = <String?>[];
    final client = MockClient((request) async {
      queries.add(request.url.queryParameters['q']);
      return http.Response('{"items":[]}', 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OnlineVocabulary(api: api, soundEnabled: false)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ni',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(queries, [null]);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ni',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(queries, [null, 'ni']);
    await tester.tap(find.byTooltip('Xóa từ khóa'));
    await tester.pumpAndSettle();
    expect(queries, [null, 'ni', null]);
  });

  testWidgets(
    'vocabulary keeps previous results on a failed page and after opening a word',
    (tester) async {
      var firstPageCalls = 0;
      var moreCalls = 0;
      var savedInDetail = false;
      Json word(String id, String hanzi) => {
        'entry_id': id,
        'hanzi': hanzi,
        'pinyin': 'pinyin',
        'vietnamese': 'nghĩa',
        'revision_id': 'revision',
      };
      final first = word('first', '你好');
      final second = word('second', '本质');
      final client = MockClient((request) async {
        final path = request.url.path;
        var status = 200;
        Json body;
        if (path == '/v1/vocabulary') {
          if (request.url.queryParameters['cursor'] == null) {
            firstPageCalls++;
            body = {
              'items': [first],
              'next_cursor': 'next',
            };
          } else if (++moreCalls == 1) {
            status = 503;
            body = {
              'code': 'UNAVAILABLE',
              'message': 'Chưa tải được trang tiếp.',
            };
          } else {
            body = {
              'items': [first, second],
            };
          }
        } else if (path == '/v1/vocabulary/second') {
          body = {
            ...second,
            'examples': [
              {
                'hanzi': '这是问题的本质。',
                'pinyin': 'zhè shì wèntí de běnzhì',
                'vietnamese': 'Đây là bản chất của vấn đề.',
              },
            ],
            'learning_item_id': savedInDetail ? 'saved' : null,
          };
        } else if (path == '/v1/study/lookups/second') {
          return http.Response('', 204);
        } else if (path == '/v1/learning-items/saved') {
          if (request.method == 'PATCH') {
            savedInDetail = false;
          }
          body = {
            ...second,
            'id': 'saved',
            'status': savedInDetail ? 'active' : 'archived',
            'version': 1,
            'notes': [],
          };
        } else if (path == '/v1/learning-items' && request.method == 'GET') {
          body = {
            'items': [
              if (savedInDetail) {...second, 'id': 'saved'},
            ],
          };
        } else if (path == '/v1/learning-items') {
          savedInDetail = true;
          body = {'id': 'saved'};
        } else {
          fail('Unexpected route: $path');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineVocabulary(api: api, soundEnabled: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Tải thêm từ'));
      expect(find.text('你好'), findsOneWidget);
      expect(find.text('Chưa tải được trang tiếp.'), findsOneWidget);
      await tap(find.text('Thử tải thêm'));
      expect(find.text('你好'), findsOneWidget);
      expect(find.text('Đang hiển thị 2 từ'), findsOneWidget);
      await tap(find.text('Xem mục từ').last);
      await tap(find.byTooltip('Nghe câu ví dụ'));
      expect(
        find.text(
          'Bật Âm thanh bài học trong Cá nhân → Sửa hồ sơ và âm thanh.',
        ),
        findsOneWidget,
      );
      await tap(find.text('Lưu vào bộ ôn'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('本质'), findsOneWidget);
      expect(find.text('Đã lưu vào bộ ôn'), findsOneWidget);
      await tap(find.text('Từ đã lưu và từ riêng'));
      await tap(find.text('本质 · pinyin'));
      await tap(find.text('Bỏ khỏi ôn tập'));
      await tap(find.text('Xác nhận'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Đã lưu vào bộ ôn'), findsNothing);
      expect(find.text('Lưu vào bộ ôn'), findsNWidgets(2));
      expect(firstPageCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('vocabulary filter sends HSK 6 on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final levels = <String?>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/vocabulary');
      levels.add(request.url.queryParameters['hsk_level']);
      return http.Response('{"items":[]}', 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineVocabulary(api: api, soundEnabled: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'HSK 6'));
    await tester.pumpAndSettle();
    expect(levels, [null, '6']);
    expect(tester.takeException(), isNull);
  });

  test('local vocabulary content preserves HSK 6 in package JSON', () {
    final word = VocabularyContent(
      hanzi: '本质',
      pinyin: 'běnzhì',
      vietnamese: 'bản chất',
      targetLevel: 6,
    );
    expect(VocabularyContent.fromJson(word.toJson()).targetLevel, 6);
  });

  for (final loadSamples in [true, false]) {
    testWidgets(
      'admin can prepare exam questions without writing JSON ($loadSamples)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final content = {
          'duration_seconds': 1200,
          'source': 'Hanyu AI',
          'license': 'Học liệu nội bộ',
          'questions': [
            if (!loadSamples)
              {
                'position': 11,
                'kind': 'reading',
                'prompt': 'Đọc câu hỏi cũ',
                'options': ['A', 'B', 'C', 'D'],
                'correct_index': 0,
                'explanation': 'Giải thích',
                'audio_media_id': null,
              },
          ],
        };
        var detail = <String, Object?>{
          'test_id': 'exam',
          'title': 'Đề kiểm thử HSK 1',
          'hsk_level': 1,
          'latest': {'id': 'revision', 'revision': 1, 'status': 'draft'},
          'content': content,
        };
        Json? submitted;
        final client = MockClient((request) async {
          final path = request.url.path;
          final Json body;
          if (path == '/v1/admin/overview') {
            body = {'draft': 1, 'in_review': 0, 'open_reports': 0};
          } else if (path == '/v1/admin/tests') {
            body = {
              'items': [detail],
            };
          } else if (path == '/v1/admin/tests/exam') {
            body = detail;
          } else if (path == '/v1/admin/tests/exam/revisions') {
            submitted = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
            detail = {
              ...detail,
              'latest': {'id': 'new', 'revision': 2, 'status': 'draft'},
              'content': submitted!['content'],
            };
            body = detail;
          } else {
            fail('Unexpected route: $path');
          }
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        });
        addTearDown(client.close);
        final api = LearnerApi(
          origin: Uri.parse('https://api.example.test'),
          client: client,
          accessToken: () => 'fixture',
          refreshToken: (_) async => null,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: OnlineAdmin(api: api)),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        final examSection = find.byKey(const ValueKey('queue:tests:draft'));
        await tester.ensureVisible(examSection);
        await tester.tap(examSection);
        await tester.pumpAndSettle();
        await tap('Đề kiểm thử HSK 1');
        expect(find.text('Nội dung và nguồn (JSON)'), findsNothing);
        if (loadSamples) {
          await tap('Điền 20 câu từ đề nháp');
          expect(find.text('10/10 câu nghe · 10/10 câu đọc'), findsOneWidget);
          expect(
            find.text('10 câu nghe cần gắn audio trước khi công bố.'),
            findsOneWidget,
          );
          final save = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Lưu phiên bản mới'),
          );
          expect(save.onPressed, isNotNull);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text('Rời khi chưa lưu?'), findsOneWidget);
          await tap('Ở lại');
          await tap('Lưu phiên bản mới');
          final questions =
              (submitted!['content'] as Json)['questions'] as List;
          expect(questions, hasLength(20));
          expect((questions.first as Json)['audio_media_id'], isNull);
        } else {
          await tap('11. Đọc câu hỏi cũ');
          final prompt = find.byWidgetPredicate(
            (w) => w is TextFormField && w.controller?.text == 'Đọc câu hỏi cũ',
          );
          await tester.ensureVisible(prompt);
          await tester.enterText(prompt, 'Đọc câu hỏi mới');
          await tester.pumpAndSettle();
          await tap('Áp dụng vào bản soạn');
          expect(find.text('11. Đọc câu hỏi mới'), findsOneWidget);
          await tap('Lưu phiên bản mới');
          expect(submitted?['expected_latest_revision'], 1);
          final saved = (submitted?['content'] as Json)['questions'] as List;
          expect((saved.single as Json)['prompt'], 'Đọc câu hỏi mới');
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final keepSaved in [true, false]) {
    testWidgets(
      'exam answer conflict preserves and resolves the local choice ($keepSaved)',
      (tester) async {
        final width = keepSaved ? 360.0 : 390.0;
        await tester.binding.setSurfaceSize(Size(width, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var reads = 0;
        final writes = <Json>[];
        final keys = <String?>[];
        final client = MockClient((request) async {
          final path = request.url.path;
          var status = 200;
          Json body;
          if (path == '/v1/tests') {
            body = {
              'items': [
                {
                  'id': 'test',
                  'title': 'Đề thử',
                  'hsk_level': 1,
                  'listening_count': 0,
                  'reading_count': 1,
                  'active_attempt_id': 'attempt',
                },
              ],
            };
          } else if (path == '/v1/test-attempts/attempt') {
            reads++;
            body = {
              'version': reads,
              'status': 'in_progress',
              'server_time': '2026-11-27T00:00:00Z',
              'deadline_at': '2026-11-27T00:10:00Z',
              'questions': [
                {
                  'id': 'q',
                  'kind': 'listening',
                  'audio_media_id': 'sample-audio',
                  'prompt': 'Câu hỏi',
                  'options': ['Đáp án A', 'Đáp án B'],
                },
                {
                  'id': 'reading',
                  'kind': 'reading',
                  'prompt': 'Câu hỏi đọc hiểu',
                  'options': ['Đáp án đọc thứ nhất', 'Đáp án đọc thứ hai'],
                },
              ],
              'answers': [
                if (reads > 1)
                  {
                    'question_id': 'q',
                    'selected_index': 1,
                    'answer_version': 1,
                  },
              ],
            };
          } else if (path.endsWith('/answers/q')) {
            writes.add(jsonDecode(utf8.decode(request.bodyBytes)) as Json);
            keys.add(request.headers['idempotency-key']);
            if (writes.length == 1) {
              status = 409;
              body = {'code': 'STALE_VERSION', 'message': 'Đáp án đã đổi.'};
            } else {
              body = {
                'question_id': 'q',
                'selected_index': 0,
                'answer_version': 2,
              };
            }
          } else {
            fail('Unexpected route: $path');
          }
          return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
        });
        addTearDown(client.close);
        final api = LearnerApi(
          origin: Uri.parse('https://api.example.test'),
          client: client,
          accessToken: () => 'fixture',
          refreshToken: (_) async => null,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: keepSaved ? Brightness.light : Brightness.dark,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(child: OnlineExams(api: api)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tap('Tiếp tục bài làm');
        expect(find.text('Câu 1 / 2'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('Thời gian còn lại')),
          findsOneWidget,
        );
        expect(find.text('Nghe đoạn ghi âm'), findsOneWidget);
        expect(find.text('Lưu đáp án'), findsNothing);
        expect(tester.takeException(), isNull);
        await tap('Đáp án A');
        await tap('Lưu đáp án');
        expect(find.text('Đã lưu trên máy chủ: Đáp án B'), findsOneWidget);
        expect(find.text('Lựa chọn của bạn: Đáp án A'), findsOneWidget);
        await tap(keepSaved ? 'Giữ đáp án đã lưu' : 'Lưu lựa chọn của tôi');
        expect(find.text('Đáp án đã lưu'), findsOneWidget);
        final option = keepSaved ? 'Đáp án B' : 'Đáp án A';
        expect(
          tester
              .widget<ListTile>(find.widgetWithText(ListTile, option))
              .selected,
          isTrue,
        );
        await tap('Câu tiếp');
        expect(find.text('Câu 2 / 2'), findsOneWidget);
        expect(find.text('Phần đọc'), findsOneWidget);
        expect(find.text('Nghe đoạn ghi âm'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Câu 2 / 2')).dy,
          inInclusiveRange(0, 200),
        );
        expect(tester.takeException(), isNull);
        expect(writes.length, keepSaved ? 1 : 2);
        if (!keepSaved) {
          expect(writes.last, {
            'selected_index': 0,
            'expected_answer_version': 1,
          });
          expect(keys[1], isNot(keys[0]));
        }
      },
    );
  }

  Json vocabularyContent(String meaning) => {
    'pinyin_display': 'péngyou',
    'vietnamese': meaning,
    'hsk_level': 1,
    'examples': [],
    'source_name': 'QA',
    'source_external_id': 'word',
    'source_version': '1',
    'license': 'Nội bộ',
  };

  Future<void> openVocabularyDraft(WidgetTester tester) async {
    final section = find.byKey(const ValueKey('queue:vocabulary:draft'));
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pumpAndSettle();
  }

  Finder meaningField() =>
      find.widgetWithText(TextFormField, 'Nghĩa tiếng Việt');

  testWidgets('admin keeps the edits typed while saving a revision', (
    tester,
  ) async {
    final response = Completer<void>();
    final posted = <Json>[];
    final item = {
      'entry_id': 'word',
      'hanzi': '朋友',
      'latest': {'id': 'old', 'revision': 1, 'status': 'draft'},
      'content': vocabularyContent('Ban đầu'),
    };
    final client = MockClient((request) async {
      final path = request.url.path;
      Json body;
      if (path == '/v1/admin/overview') {
        body = {'draft': 1, 'in_review': 0, 'open_reports': 0};
      } else if (path == '/v1/admin/vocabulary') {
        body = {
          'items': [item],
        };
      } else if (path == '/v1/admin/vocabulary/word') {
        body = item;
      } else if (path == '/v1/admin/vocabulary/word/revisions') {
        final payload = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
        posted.add(payload);
        if (posted.length == 1) await response.future;
        body = {
          ...item,
          'latest': {
            'id': 'new',
            'revision': posted.length + 1,
            'status': 'draft',
          },
          'content': payload['content'],
        };
      } else {
        fail('Unexpected route: $path');
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OnlineAdmin(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label, {bool settle = true}) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      if (settle) await tester.pumpAndSettle();
    }

    await openVocabularyDraft(tester);
    await tap('朋友');
    final editor = meaningField();
    await tester.enterText(editor, 'Đã gửi');
    await tester.pump();
    await tap('Lưu phiên bản mới', settle: false);
    await tester.pump();
    expect(posted, hasLength(1));
    await tester.enterText(editor, 'Gõ thêm');
    response.complete();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: editor, matching: find.byType(EditableText)),
          )
          .controller
          .text,
      'Gõ thêm',
    );
    expect(find.text('Còn chỉnh sửa chưa lưu.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Gửi duyệt'))
          .onPressed,
      isNull,
    );
    await tap('Lưu phiên bản mới');
    expect(posted[1], {
      'expected_latest_revision': 2,
      'content': vocabularyContent('Gõ thêm'),
    });
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Gửi duyệt'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('admin can review a newer revision and keep their draft', (
    tester,
  ) async {
    final posted = <Json>[];
    Json item(int revision, Json content) => {
      'entry_id': 'word',
      'hanzi': '朋友',
      'latest': {
        'id': 'rev-$revision',
        'revision': revision,
        'status': 'draft',
      },
      'content': content,
    };
    final client = MockClient((request) async {
      final path = request.url.path;
      Json body;
      var status = 200;
      if (path == '/v1/admin/overview') {
        body = {'draft': 1, 'in_review': 0, 'open_reports': 0};
      } else if (path == '/v1/admin/vocabulary') {
        body = {
          'items': [item(1, vocabularyContent('Ban đầu'))],
        };
      } else if (path == '/v1/admin/vocabulary/word') {
        body = posted.isEmpty
            ? item(1, vocabularyContent('Ban đầu'))
            : item(2, vocabularyContent('Bản trên máy chủ'));
      } else if (path == '/v1/admin/vocabulary/word/revisions') {
        final payload = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
        posted.add(payload);
        if (posted.length == 1) {
          status = 409;
          body = {'code': 'STALE_VERSION', 'message': 'Đã có phiên bản mới.'};
        } else {
          body = item(3, payload['content'] as Json);
        }
      } else {
        fail('Unexpected route: $path');
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OnlineAdmin(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await openVocabularyDraft(tester);
    await tap('朋友');
    final editor = meaningField();
    const draft = 'Bản soạn của mình';
    await tester.enterText(editor, draft);
    await tester.pump();
    await tap('Lưu phiên bản mới');
    await tap('Xem phiên bản mới');
    expect(find.text('Máy chủ đang ở phiên bản 2'), findsOneWidget);
    await tap('Dùng phiên bản này làm mốc');
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: editor, matching: find.byType(EditableText)),
          )
          .controller
          .text,
      draft,
    );
    expect(posted, hasLength(1));
    await tap('Lưu phiên bản mới');
    expect(posted[1], {
      'expected_latest_revision': 2,
      'content': vocabularyContent('Bản soạn của mình'),
    });
  });

  test(
    'offline sync isolates rejection and pauses on expired session',
    () async {
      final storage = MemoryPreferences();
      final queue = OfflineAttemptQueue(storage, 'owner');
      for (final id in ['a', 'b', 'c', 'd']) {
        await queue.enqueue(QueuedStudyAttempt(id, 'lesson', {'revision': 1}));
      }
      final sent = <String>[];
      await expectLater(
        queue.sync((attempt) async {
          sent.add(attempt.id);
          if (attempt.id == 'a') {
            throw const LearnerApiError('NOT_FOUND', 'Bài không còn khả dụng.');
          }
          if (attempt.id == 'c') {
            throw const LearnerApiError('UNAUTHORIZED', 'Phiên đã hết hạn.');
          }
          return {'correct': true, 'feedback': 'Tốt lắm'};
        }),
        throwsA(isA<LearnerApiError>()),
      );
      expect(sent, ['a', 'b', 'c']);
      final reopened = OfflineAttemptQueue(storage, 'owner');
      final rejected = (await reopened.rejected()).single;
      expect(rejected.attempt.id, 'a');
      expect(rejected.reason, 'Bài không còn khả dụng.');
      expect((await reopened.pending()).map((item) => item.id), ['c', 'd']);
      final saved = (await reopened.results()).single;
      expect(saved.attempt.id, 'b');
      expect(saved.response, {'correct': true, 'feedback': 'Tốt lắm'});
      expect(
        await OfflineAttemptQueue(storage, 'another-user').results(),
        isEmpty,
      );
      await reopened.sync((attempt) async {
        sent.add(attempt.id);
        return {'correct': false};
      });
      expect(sent, ['a', 'b', 'c', 'c', 'd']);
      await reopened.acknowledge(rejected.attempt.id);
      expect(await reopened.rejected(), isEmpty);
    },
  );

  testWidgets(
    'history retains both pages after a failed page and a detail visit',
    (tester) async {
      var pageRequests = 0;
      var detailRequests = 0;
      final client = MockClient((request) async {
        final path = request.url.path;
        Json body;
        var status = 200;
        Json row(String id) => {
          'id': id,
          'title': 'Phiên $id',
          'status': id == '1' ? 'active' : 'ended',
          'completed_turns': 1,
          'created_at': '2026-12-13T14:25:00Z',
          'hsk_level': 3,
        };
        if (path.endsWith('/scenarios')) {
          body = {'items': []};
        } else if (path.endsWith('/sessions')) {
          pageRequests++;
          if (request.url.queryParameters['cursor'] == null) {
            body = {
              'items': [for (var i = 1; i <= 20; i++) row('$i')],
              'next_cursor': 'next',
            };
          } else if (pageRequests == 2) {
            status = 503;
            body = {'code': 'UNAVAILABLE', 'message': 'Chưa tải được lịch sử.'};
          } else {
            body = {
              'items': [row('20'), row('21')],
            };
          }
        } else if (path.endsWith('/sessions/21')) {
          detailRequests++;
          body = {
            ...row('21'),
            'completed_turns': 2,
            'scenario': {
              'title': 'Phiên 21',
              'learner_role': 'Khách',
              'max_turns': 8,
              'opening': {
                'hanzi': '你好',
                'pinyin': 'nǐ hǎo',
                'vietnamese': 'Xin chào',
              },
            },
            'turns': [],
          };
        } else {
          fail('Unexpected route: $path');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineRoleplay(api: api, level: 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Lịch sử hội thoại');
      expect(find.text('Tiếp tục hội thoại'), findsOneWidget);
      expect(find.text('Đang luyện'), findsOneWidget);
      expect(find.text('13/12/2026 21:25 · HSK 3 · 1 lượt'), findsNWidgets(20));
      await tap('Tải thêm');
      expect(find.text('Chưa tải được lịch sử.'), findsOneWidget);
      expect(find.text('Phiên 20'), findsOneWidget);
      await tap('Thử lại');
      expect(find.text('Phiên 20'), findsOneWidget);
      await tap('Phiên 21');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Phiên 21').hitTestable(), findsOneWidget);
      expect(find.text('13/12/2026 21:25 · HSK 3 · 2 lượt'), findsOneWidget);
      expect(pageRequests, 3);
      expect(detailRequests, 2);
    },
  );

  testWidgets('roleplay saves the selected Hanzi with the originating turn', (
    tester,
  ) async {
    Json? submitted;
    final client = MockClient((request) async {
      final body = switch (request.url.path) {
        '/v1/roleplay/scenarios' => {'items': []},
        '/v1/roleplay/sessions' => {
          'items': [
            {
              'id': 'session',
              'title': 'Hỏi giá',
              'status': 'ended',
              'completed_turns': 1,
            },
          ],
        },
        '/v1/roleplay/sessions/session' => {
          'id': 'session',
          'status': 'ended',
          'completed_turns': 1,
          'scenario': {
            'title': 'Hỏi giá',
            'learner_role': 'Khách',
            'max_turns': 8,
            'opening': {
              'hanzi': '你好',
              'pinyin': 'nǐ hǎo',
              'vietnamese': 'Xin chào',
            },
          },
          'turns': [
            {
              'id': 'turn',
              'transcript': '多少钱？',
              'reply_hanzi': '欢迎光临',
              'reply_pinyin': 'huānyíng guānglín',
              'reply_vietnamese': 'Chào mừng',
              'content_score': 100,
              'feedback': {
                'summary_vi': 'Thiếu lượng từ.',
                'issues': [
                  {
                    'original': '一衣服',
                    'suggestion': '一件衣服',
                    'explanation_vi': 'Áo dùng lượng từ 件.',
                  },
                ],
              },
            },
          ],
        },
        '/v1/learning-items' => {'id': 'saved'},
        _ => fail('Unexpected route: ${request.url.path}'),
      };
      if (request.url.path == '/v1/learning-items') {
        submitted = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'fixture',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnlineRoleplay(api: api, level: 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Lịch sử hội thoại');
    await tap('Hỏi giá');
    expect(find.text('Tổng kết hội thoại'), findsOneWidget);
    expect(find.text('Bạn đã nói 1 câu, 1 chỗ nên nói lại:'), findsOneWidget);
    expect(find.text('一件衣服'), findsOneWidget);
    final reply = tester.widget<SelectableText>(find.byType(SelectableText));
    reply.onSelectionChanged!(
      const TextSelection(baseOffset: 0, extentOffset: 2),
      SelectionChangedCause.longPress,
    );
    await tester.pump();
    expect(find.text('Độ khớp nội dung câu mẫu: 100/100'), findsOneWidget);
    await tap('Lưu từ');
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '欢迎',
    );
    await tap('Lưu từ riêng');
    expect(submitted, {
      'source': {
        'kind': 'personal_new',
        'personal': {
          'hanzi': '欢迎',
          'pinyin': null,
          'vietnamese': null,
          'source': {'kind': 'roleplay', 'resource_id': 'turn'},
        },
      },
    });
  });

  testWidgets(
    'editing while saving cannot retry a new payload with the old key',
    (tester) async {
      final text = ValueNotifier('old');
      addTearDown(text.dispose);
      final first = Completer<void>();
      final calls = <(String, String)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: text,
              builder: (context, intent, _) => AsyncCommitButton(
                label: 'Lưu',
                intentKey: intent,
                describeError: (_) => 'Thử lại mạng',
                onCommit: (id) {
                  calls.add((intent, id));
                  if (calls.length == 1) return first.future;
                  if (calls.length == 2) {
                    return Future.error(StateError('network'));
                  }
                  return Future.value();
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Lưu'));
      await tester.pump();
      text.value = 'new';
      await tester.pump();
      first.completeError(StateError('old failed'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại mạng'), findsNothing);
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại mạng'), findsOneWidget);
      await tester.tap(find.text('Thử lại · Lưu'));
      await tester.pumpAndSettle();
      expect(calls.map((call) => call.$1), ['old', 'new', 'new']);
      expect(calls[0].$2, isNot(calls[1].$2));
      expect(calls[1].$2, calls[2].$2);
    },
  );

  test('offline acknowledgements preserve a new row and unacknowledged legacy rows', () async {
    final storage = MemoryPreferences();
    final queue = OfflineAttemptQueue(storage, 'owner');
    final anotherTab = OfflineAttemptQueue(storage, 'owner');
    final otherOwner = OfflineAttemptQueue(storage, 'other');
    const legacyOne = QueuedStudyAttempt('legacy-1', 'lesson', {'revision': 1});
    const legacyTwo = QueuedStudyAttempt('legacy-2', 'lesson', {'revision': 1});
    const pending = QueuedStudyAttempt('new', 'lesson', {'revision': 2});
    storage.values['hanyu.online.owner.attempts'] = [
      legacyOne.encode(),
      legacyTwo.encode(),
    ];
    expect((await queue.pending()).map((attempt) => attempt.id), [
      'legacy-1',
      'legacy-2',
    ]);

    await Future.wait([
      anotherTab.enqueue(pending),
      queue.acknowledge('legacy-1'),
    ]);
    expect((await anotherTab.pending()).map((attempt) => attempt.id), [
      'legacy-2',
      'new',
    ]);
    expect(await otherOwner.pending(), isEmpty);

    await queue.acknowledge('legacy-2');
    expect(storage.values.containsKey('hanyu.online.owner.attempts'), isFalse);
    expect((await queue.pending()).single.body, pending.body);
    await queue.acknowledge('new');
    expect(await anotherTab.pending(), isEmpty);
  });

  testWidgets(
    'exam conflicts require loading remote answers and confirming again',
    (tester) async {
      var version = 1;
      var versionReads = 0;
      final submitted = <int>[];
      Json replyAnswer(int index, int revision) => {
        'question_id': 'q',
        'selected_index': index,
        'answer_version': revision,
      };
      final client = MockClient((request) async {
        final path = request.url.path;
        Json body;
        int status = 200;
        if (path == '/v1/tests') {
          body = {
            'items': [
              {
                'id': 'test',
                'title': 'Đề thử',
                'hsk_level': 1,
                'listening_count': 0,
                'reading_count': 1,
                'active_attempt_id': 'attempt',
              },
              {
                'id': 'second-test',
                'title': 'Đề thứ hai cùng cấp',
                'hsk_level': 1,
                'listening_count': 10,
                'reading_count': 10,
                'active_attempt_id': null,
              },
            ],
          };
        } else if (path == '/v1/test-attempts/attempt') {
          versionReads++;
          body = {
            'version': version,
            'status': 'in_progress',
            'server_time': '2026-11-27T00:00:00Z',
            'deadline_at': '2026-11-27T00:20:00Z',
            'questions': [
              {
                'id': 'q',
                'kind': 'reading',
                'prompt': 'Câu hỏi',
                'options': ['Đáp án A', 'Đáp án B'],
              },
            ],
            'answers': version == 1
                ? []
                : [replyAnswer(version == 3 ? 1 : 0, version - 1)],
          };
        } else if (path.endsWith('/answers/q')) {
          body = replyAnswer(0, 1);
          version = 2;
        } else if (path.endsWith('/submit')) {
          final expected =
              (jsonDecode(utf8.decode(request.bodyBytes))
                      as Json)['expected_version']
                  as int;
          submitted.add(expected);
          if (expected != version) {
            status = 409;
            body = {'code': 'STALE_VERSION', 'message': 'Dữ liệu đã đổi'};
          } else {
            body = {
              'status': 'submitted',
              'score': 1,
              'listening_score': 0,
              'reading_score': 1,
              'answers': [
                {
                  'prompt': 'Câu đã trả lời đúng',
                  'options': ['Đáp án A', 'Đáp án B'],
                  'selected_index': 0,
                  'correct_index': 0,
                  'is_correct': true,
                },
                {
                  'prompt': 'Câu cần xem lại',
                  'options': ['Một', 'Hai'],
                  'selected_index': 0,
                  'correct_index': 1,
                  'is_correct': false,
                  'explanation': 'Giải thích đáp án mẫu',
                },
                {
                  'prompt': 'Câu chưa trả lời',
                  'options': ['Có', 'Không'],
                  'selected_index': null,
                  'correct_index': 1,
                  'is_correct': false,
                },
              ],
            };
          }
        } else {
          fail('Unexpected route: $path');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'fixture',
        refreshToken: (_) async => null,
      );
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(child: OnlineExams(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      expect(find.text('Chọn cấp HSK'), findsOneWidget);
      expect(find.text('Đề thử'), findsOneWidget);
      expect(find.text('Đề thứ hai cùng cấp'), findsOneWidget);
      expect(find.text('Đang làm'), findsOneWidget);
      expect(find.text('Chưa công bố đề nghe–đọc'), findsNWidgets(5));
      expect(tester.takeException(), isNull);
      await tap('Tiếp tục bài làm');
      await tap('Đáp án A');
      await tap('Lưu đáp án');
      version = 3; // A second device edits an answer after the local save.
      await tap('Nộp bài');
      await tap('Xác nhận nộp');
      expect(submitted, [2]);
      expect(versionReads, 2);
      expect(find.textContaining('Hãy xem lại'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, 'Đáp án B'))
            .selected,
        isTrue,
      );
      await tap('Nộp bài');
      await tap('Xác nhận nộp');
      expect(submitted, [2, 3]);
      expect(versionReads, 2);
      expect(find.text('Kết quả · 1 điểm'), findsOneWidget);
      expect(find.text('1/3 câu đúng'), findsOneWidget);
      expect(find.text('Bỏ trống 1 câu'), findsOneWidget);
      expect(find.text('Câu 1'), findsOneWidget);
      await tap('Cần ôn (2)');
      expect(find.text('Câu 1'), findsNothing);
      expect(find.text('Câu 3'), findsOneWidget);
      await tap('Câu 2');
      expect(find.text('Đáp án đúng: Hai'), findsOneWidget);
      expect(find.text('Giải thích đáp án mẫu'), findsOneWidget);
      await tap('Tất cả (3)');
      expect(find.text('Câu 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('submitted exam mistakes reopen and can be practised again', (
    tester,
  ) async {
    var bookLoads = 0;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.headers['authorization'], 'Bearer learner');
      final response = switch (request.url.path) {
        '/v1/study/mistakes' => {
          'items': [
            for (final reference in ['wrong-listening', 'wrong-reading'])
              {
                'source': 'exam',
                'event_id': 'completed-exam',
                'reference': reference,
                'happened_at': '2026-11-27T00:20:00Z',
              },
          ],
        },
        '/v1/test-attempts/completed-exam/result' => {
          'answers': [
            {
              'question_id': 'wrong-listening',
              'prompt': 'Câu nghe cần luyện',
              'options': ['Một', 'Hai'],
              'selected_index': 0,
              'correct_index': 1,
              'is_correct': false,
              'explanation': 'Giải thích câu nghe',
            },
            {
              'question_id': 'blank',
              'prompt': 'Câu bỏ trống',
              'selected_index': null,
              'is_correct': false,
            },
            {
              'question_id': 'wrong-reading',
              'prompt': 'Câu đọc cần luyện',
              'options': ['Có', 'Không'],
              'selected_index': 1,
              'correct_index': 0,
              'is_correct': false,
            },
          ],
        },
        '/v1/test-attempts/completed-exam' => {
          'questions': [
            {'id': 'wrong-listening', 'audio_media_id': 'saved-clip'},
            {'id': 'wrong-reading', 'audio_media_id': null},
          ],
        },
        _ => fail('Unexpected route: ${request.url.path}'),
      };
      if (request.url.path == '/v1/study/mistakes') bookLoads++;
      return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://api.example.test'),
      client: client,
      accessToken: () => 'learner',
      refreshToken: (_) async => null,
    );
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> openBook() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineStudyMistakes(api: api, soundEnabled: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await openBook();
    expect(find.text('Luyện lại câu sai'), findsOneWidget);
    expect(find.text('wrong-listening'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await openBook();
    expect(bookLoads, 2);

    await tap('Luyện lại câu sai');
    expect(find.text('Câu 1 / 2'), findsOneWidget);
    expect(find.text('Nghe đoạn ghi âm'), findsOneWidget);
    expect(find.text('Đáp án đúng: Hai'), findsNothing);
    await tap('Hai');
    await tap('Kiểm tra đáp án');
    expect(find.textContaining('Giải thích câu nghe'), findsOneWidget);
    await tap('Câu tiếp');
    expect(find.text('Câu đọc cần luyện'), findsOneWidget);
    expect(find.text('Nghe đoạn ghi âm'), findsNothing);
    await tap('Có');
    await tap('Kiểm tra đáp án');
    await tap('Hoàn thành lượt luyện');
    expect(find.text('Đã luyện xong'), findsOneWidget);
    expect(find.textContaining('2 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
