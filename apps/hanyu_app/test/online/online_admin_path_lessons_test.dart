import 'dart:convert';

import 'package:doanchuyennganh2/shared/online/online_widgets.dart'
    show OnlineAction;
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_path_lessons.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_content_fields.dart';
import 'package:doanchuyennganh2/features/admin/online/lesson_example_drafts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'review group suggestions, stale content skipped and only approved drafts saved',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final writes = <String>[];
      final apiClient = MockClient((request) async {
        final path = request.url.path;
        Json reply;
        if (request.method == 'GET') {
          reply = {
            'archived': false,
            'latest': {
              'revision': 1,
              'status': 'published',
              'id': path.endsWith('/2') ? 'new' : 'old',
            },
            'content': {'examples': [], 'license': 'demo'},
          };
        } else {
          writes.add(path);
          final body = jsonDecode(request.body) as Json;
          if (path.endsWith('/vocabulary-coach')) {
            reply = {
              'output': {
                'examples': [
                  {
                    'hanzi': '我看书。',
                    'pinyin': 'Wǒ kàn shū.',
                    'vietnamese': 'Tôi đọc sách.',
                  },
                ],
              },
              'provider': 'openrouter',
              'model': 'fixture',
            };
          } else {
            expect(path, '/v1/admin/vocabulary/1/revisions');
            expect(body['expected_latest_revision'], 1);
            final example = jsonRows(
              body['content'] as Json,
              'examples',
            ).single;
            expect(example['vietnamese'], 'Tôi đang đọc sách.');
            expect((example['provenance'] as Json)['provider'], 'openrouter');
            reply = {
              'latest': {'status': 'draft'},
            };
          }
        }
        return http.Response.bytes(utf8.encode(jsonEncode(reply)), 200);
      });
      addTearDown(apiClient.close);
      final api = LearnerApi(
        origin: Uri.parse('https://test.invalid'),
        client: apiClient,
        accessToken: () => 'token',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LessonExampleDrafts(
              api: api,
              level: 1,
              words: [
                for (final id in ['1', '2'])
                  {
                    'entry_id': id,
                    'revision_id': 'old',
                    'hanzi': '书',
                    'vietnamese': 'sách $id',
                  },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['书 · sách 1', '书 · sách 2', 'Tạo ví dụ']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(writes, ['/v1/admin/vocabulary-coach']);
      expect(find.textContaining('Đã có thay đổi'), findsOneWidget);
      final sentence = find.text('Tôi đọc sách.');
      await tester.ensureVisible(sentence);
      await tester.tap(sentence);
      await tester.pumpAndSettle();
      final meaning = find.widgetWithText(TextFormField, 'Nghĩa Việt');
      await tester.ensureVisible(meaning);
      await tester.enterText(meaning, 'Tôi đang đọc sách.');
      final save = find.text('Lưu nháp đã chọn');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes.length, 2);
      expect(find.text('Đã lưu nháp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [360.0, 768.0, 1366.0]) {
    testWidgets('relation search, focus and duplicate guard at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 810);
      addTearDown(tester.view.reset);
      final client = MockClient((request) async {
        expect(request.url.path, '/v1/admin/path-words');
        expect(request.url.queryParameters['q'], '学');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'items': [
                {'entry_id': 'first', 'hanzi': '学', 'vietnamese': 'học'},
                {'entry_id': 'second', 'hanzi': '学习', 'vietnamese': 'học tập'},
              ],
            }),
          ),
          200,
        );
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://test.invalid'),
        client: client,
        accessToken: () => 'token',
        refreshToken: (_) async => null,
      );
      Json content = {'hsk_level': 1, 'examples': []};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Material(
                child: StatefulBuilder(
                  builder: (context, refresh) => AdminContentFields(
                    api: api,
                    entryId: 'first',
                    kind: 'vocabulary',
                    content: content,
                    onChanged: (value) => refresh(() => content = value),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Cấu tạo và từ liên quan'));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Tìm từ đã công bố');
      await tester.ensureVisible(search);
      await tester.enterText(search, '学');
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final links = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Thêm liên kết',
      );
      expect(links, findsNWidgets(2));
      expect(tester.widget<IconButton>(links.first).onPressed, isNull);
      await tester.ensureVisible(links.last);
      await tester.tap(links.last);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(links.last).onPressed, isNull);
      expect(find.text('学习 · học tập'), findsOneWidget);
      expect((content['study_details'] as Json)['related'], [
        {'kind': 'confusable', 'entry_id': 'second'},
      ]);
      await tester.ensureVisible(find.byTooltip('Bỏ liên kết'));
      await tester.tap(find.byTooltip('Bỏ liên kết'));
      await tester.pumpAndSettle();
      expect(find.text('学习 · học tập'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('admin chooses published words and creates an editable draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final words = [
      for (var i = 0; i < 10; i++)
        {
          'entry_id': 'word-$i',
          'revision_id': 'rev-$i',
          'hanzi': '词$i',
          'pinyin': 'cí',
          'vietnamese': 'từ $i',
          'live': true,
          'example_hanzi': '我学词$i。',
          'example_vietnamese': 'Tôi học từ $i.',
        },
    ];
    Json? draft;
    var partial = true;
    final client = MockClient((request) async {
      final path = request.url.path;
      Json result;
      if (path == '/v1/admin/path-lessons') {
        result = {'items': [], 'next_offset': null};
      } else if (path == '/v1/admin/path-words') {
        result = {
          'items': partial ? words.take(4).toList() : words,
          'next_offset': null,
        };
      } else if (path.endsWith('/draft')) {
        final body = jsonDecode(request.body) as Json;
        expect(body['expected_revision'], partial ? 0 : 1);
        if (partial) {
          expect(body['quiz_modes'], List.filled(5, 'auto'));
        } else {
          expect(body['quiz_modes'], ['fill', 'auto', 'auto', 'auto', 'auto']);
        }
        expect(
          body['entry_ids'],
          words.take(partial ? 4 : 10).map((word) => word['entry_id']).toList(),
        );
        expect(body['title'], 'Bài thử');
        final item = {
          'id': 'lesson-test',
          'title': body['title'],
          'hsk_level': 1,
          'position': 1,
          'revision': partial ? 1 : 2,
          'status': 'draft',
          'word_count': partial ? 4 : 10,
        };
        draft = {
          ...item,
          'published_revision': null,
          'words': partial ? words.take(4).toList() : words,
          'quiz_modes': body['quiz_modes'],
          'preview': partial
              ? []
              : [
                  {
                    'hanzi': '我学___。',
                    'kind': 'fill',
                    'options': ['词1', '词2', '词0', '词3'],
                  },
                ],
          'history': [item],
        };
        result = draft!;
      } else {
        throw StateError('Unexpected request $path');
      }
      return http.Response.bytes(utf8.encode(jsonEncode(result)), 200);
    });
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://test.invalid'),
      client: client,
      accessToken: () => 'token',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: OnlineAdminPathLessons(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo bài học'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Tên bài học'),
      'Bài thử',
    );
    await tester.tap(find.text('Tìm từ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('còn thiếu 6 từ'), findsNothing);
    final bulk = find.text('Thêm 4 từ vào bài');
    await tester.ensureVisible(bulk);
    await tester.tap(bulk);
    await tester.pumpAndSettle();
    expect(find.text('Câu 5'), findsNothing);
    final partialSave = find.text('Lưu bản nháp mới');
    await tester.ensureVisible(partialSave);
    await tester.tap(partialSave);
    await tester.pumpAndSettle();
    expect(draft?['word_count'], 4);
    expect(find.text('v1 · Bản nháp'), findsWidgets);
    final send = find.text('Gửi duyệt');
    await tester.ensureVisible(send);
    expect(
      tester
          .widget<OnlineAction>(find.widgetWithText(OnlineAction, 'Gửi duyệt'))
          .enabled,
      isTrue,
    );
    expect(find.textContaining('Sẵn sàng gửi duyệt'), findsOneWidget);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Gửi duyệt?'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    partial = false;
    await tester.ensureVisible(find.text('Tìm từ'));
    await tester.tap(find.text('Tìm từ'));
    await tester.pumpAndSettle();
    for (var i = 4; i < 10; i++) {
      final add = find.byTooltip('Thêm từ').at(i);
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
    }
    tester.view.physicalSize = const Size(360, 780);
    await tester.pumpAndSettle();
    final word = find.text('1. 词0 · từ 0');
    await tester.ensureVisible(word);
    await tester.tap(word);
    await tester.pumpAndSettle();
    expect(find.text('我学词0。'), findsOneWidget);
    final mode = find.byKey(const ValueKey('quiz-1-0'));
    await tester.ensureVisible(mode);
    await tester.tap(mode);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Điền từ').last);
    await tester.pumpAndSettle();
    final save = find.text('Lưu bản nháp mới');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(draft, isNotNull);
    final preview = find.text('Câu 1 · 我学___。');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('C. 词0'), findsOneWidget);
    expect(find.text('v2 · Bản nháp'), findsWidgets);
    expect(find.text('Gửi duyệt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
