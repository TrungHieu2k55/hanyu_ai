import 'dart:convert';

import 'package:doanchuyennganh2/features/vocabulary_path/presentation/word_progress_panel.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_mistake_scope.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';

import 'package:crypto/crypto.dart';
import 'package:doanchuyennganh2/features/admin/online/online_admin_packages.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/data/lesson_mistake_store.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/data/vocabulary_offline_store.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/path_models.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/learning_plan_screen.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/vocabulary_coach_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:doanchuyennganh2/core/media/practice_media.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/vocabulary_speech_practice.dart';

import '../practice/local_practice_ui_test.dart' show FakeRecorder, FakePlayer;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

LearnerApi api(http.Client client) => LearnerApi(
  origin: Uri.parse('https://example.test'),
  client: client,
  accessToken: () => 'token',
  refreshToken: (_) async => null,
);
http.Response reply(Json value) =>
    http.Response.bytes(utf8.encode(jsonEncode(value)), 200);

void main() {
  setUp(() {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
  });
  test(
    'word recall keeps immutable keys on lost response and isolates owners',
    () async {
      const word = '1a0540bc-7c38-4c74-b72d-84ad2efda0b1';
      final offline = LessonMistakeStore('first');
      await offline.recall.record(
        'lesson-hsk-4:v2',
        word,
        'meaning',
        'trà sữa',
      );
      await offline.recall.record('lesson-hsk-4:v2', word, 'flashcard', null);
      expect(await offline.pendingCount(), 2);
      expect(await LessonMistakeStore('second').pendingCount(), 0);
      final receipts = <String, String>{};
      var dropFirst = true;
      final client = MockClient((request) async {
        expect(
          request.url.path,
          '/v1/study/vocabulary-path/lesson-hsk-4/recall',
        );
        if (request.method == 'GET') {
          return reply({
            'revision': 2,
            'items': [
              {'entry_id': word, 'seen': 2, 'correct': 0, 'incorrect': 1},
            ],
          });
        }
        final id = request.headers['Idempotency-Key']!;
        expect(receipts.putIfAbsent(id, () => request.body), request.body);
        if (dropFirst) {
          dropFirst = false;
          throw http.ClientException('lost response');
        }
        return reply({'accepted': 1});
      });
      addTearDown(client.close);
      final otherDevice = LessonMistakeStore('first', api: api(client));
      await expectLater(otherDevice.syncPending(), throwsA(anything));
      expect(await offline.pendingCount(), 2);
      await Future.wait([otherDevice.syncPending(), otherDevice.syncPending()]);
      expect(receipts.length, 2);
      expect(await offline.pendingCount(), 0);
      expect(
        (await otherDevice.recall.read('lesson-hsk-4:v2'))
            .items
            .single['incorrect'],
        1,
      );
      expect(
        ((await offline.recall.read('lesson-hsk-4:v2')).items).single['seen'],
        2,
      );
      expect((await offline.recall.read('lesson-hsk-4:v3')).items, isEmpty);
      expect(
        (await LessonMistakeStore('second').recall.read('lesson-hsk-4:v2'))
            .items,
        isEmpty,
      );
    },
  );

  test(
    'sessions resume across fresh devices and keep prior accounts separate',
    () async {
      Json? remote;
      var writes = 0;
      final client = MockClient((request) async {
        if (request.method == 'PUT') {
          writes++;
          remote = jsonDecode(request.body) as Json;
          return reply(remote!);
        }
        return reply({'state': remote});
      });
      addTearDown(client.close);
      final one = LessonMistakeStore('learner-one');
      final run = {
        'mode': 'sentence',
        'runs': {
          'sentence': {
            'sentenceSelection': [2, 0],
          },
        },
      };
      await one.saveSession('lesson:test:v3', run);
      final online = LessonMistakeStore('learner-one', api: api(client));
      await online.syncPending();
      await online.syncPending();
      expect(writes, 1);
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final two = LessonMistakeStore('learner-one', api: api(client));
      expect(await two.readSession('lesson:test:v3'), run);
      expect(await two.pendingCount(), 0);
      await two.syncPending();
      expect(writes, 1);
      expect(
        await LessonMistakeStore('learner-one').readSession('lesson:test:v3'),
        run,
      );
      expect(
        await LessonMistakeStore('another-learner')
            .readSession('lesson:test:v3'),
        isNull,
      );
      expect(
        await LessonMistakeStore('learner-one').readSession('lesson:test:v4'),
        isNull,
      );
    },
  );

  testWidgets(
    'word progress loads on demand, separates views from recall and shows SM-2',
    (tester) async {
      var reads = 0;
      final client = MockClient((request) async {
        reads++;
        return reply({
          'revision': 2,
          'items': [
            {
              'entry_id': 'tea',
              'seen': 3,
              'correct': 1,
              'incorrect': 1,
              'last_attempt': '2026-05-17T10:00:00Z',
              'last_quality': 3,
              'due_at': '2026-05-18T10:00:00Z',
            },
          ],
        });
      });
      addTearDown(client.close);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.learner,
          home: Scaffold(
            body: LessonMistakeScope(
              store: LessonMistakeStore('a', api: api(client)),
              child: const SingleChildScrollView(
                child: WordProgressPanel(
                  revisionKey: 'test:v2',
                  words: [PathWord('tea', '茶', 'chá', 'trà', '', '')],
                ),
              ),
            ),
          ),
        ),
      );
      expect(reads, 0);
      await tester.tap(find.text('Tiến độ từng từ'));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.text('3 lượt · 1 đúng · 1 sai'), findsOneWidget);
      expect(find.text('Tự đánh giá · Khó'), findsOneWidget);
      expect(find.text('Lịch ôn · 18/5/2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('session resumes locally and stays isolated per account', () async {
    final a = LessonMistakeStore('a');
    await a.saveSession('lesson', {'mode': 'meaning', 'runs': {}});
    final resumed = await LessonMistakeStore('a').readSession('lesson');
    expect(resumed?['mode'], 'meaning');
    expect(await LessonMistakeStore('b').readSession('lesson'), isNull);
  });
  test(
    'pending offline session sync is acknowledged and account isolated',
    () async {
      final local = LessonMistakeStore('sync-a');
      await local.saveSession('lesson', {'mode': 'meaning', 'runs': {}});
      expect(await local.pendingCount(), 1);
      var writes = 0;
      final client = MockClient((request) async {
        writes++;
        final body = jsonDecode(request.body) as Json;
        return reply({
          'payload': body['payload'],
          'at': (body['at'] as String).replaceFirst('Z', '+00:00'),
        });
      });
      final online = LessonMistakeStore('sync-a', api: api(client));
      await online.syncPending();
      expect(await online.pendingCount(), 0);
      await online.syncPending();
      expect(writes, 1);
      expect(await LessonMistakeStore('sync-b').pendingCount(), 0);
      client.close();
    },
  );
  test('legacy session migrates once and revisions remain isolated', () async {
    final store = LessonMistakeStore('revision-owner');
    await store.saveSession('legacy', {'mode': 'meaning', 'runs': {}});
    expect(
      (await store.migrateLegacySession('legacy', 'lesson:id:v1'))?['mode'],
      'meaning',
    );
    expect(await store.readSession('lesson:id:v2'), isNull);
    expect(await store.migrateLegacySession('legacy', 'lesson:id:v2'), isNull);
    expect(await store.readSession('lesson:id:v1'), isNotNull);
  });
  test(
    'offline session conflict adopts newer server state without retrying',
    () async {
      final offline = LessonMistakeStore('conflict-user');
      await offline.saveSession('lesson:a:v1', {'mode': 'meaning', 'runs': {}});
      var writes = 0;
      final newer = DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 1))
          .toIso8601String();
      final payload = {'mode': 'flashcard', 'runs': {}};
      final client = MockClient((request) async {
        if (request.method == 'PUT') {
          writes++;
          return reply({'payload': payload, 'at': newer});
        }
        return reply({
          'state': {'payload': payload, 'at': newer},
        });
      });
      final online = LessonMistakeStore('conflict-user', api: api(client));
      await online.syncPending();
      expect(await online.pendingCount(), 0);
      await online.syncPending();
      expect(writes, 1);
      expect((await offline.readSession('lesson:a:v1'))?['mode'], 'flashcard');
      expect(await offline.readSession('lesson:a:v2'), isNull);
      expect(
        await LessonMistakeStore('other-user').readSession('lesson:a:v1'),
        isNull,
      );
      client.close();
    },
  );
  test('offline pack validates hash and is isolated by account', () async {
    // An empty published pack remains honest and is still versioned.
    final client = MockClient(
      (_) async => reply({
        'format_version': 1,
        'level': 4,
        'version': sha256.convert(utf8.encode('[]')).toString(),
        'items': [],
      }),
    );
    final store = VocabularyOfflineStore(owner: 'a', api: api(client));
    expect(await store.download(4), isEmpty);
    expect(
      await VocabularyOfflineStore(owner: 'b', api: api(client)).read(4),
      isEmpty,
    );
    client.close();
  });
  test(
    'offline image checksum and interrupted update preserve previous pack',
    () async {
      final bytes = [1, 2, 3, 4];
      final word = <String, dynamic>{
        'entry_id': 'word',
        'hanzi': '你好',
        'pinyin': 'nǐ hǎo',
        'vietnamese': 'xin chào',
        'example_hanzi': '你好！',
        'example_vietnamese': 'Xin chào!',
        'illustration': {'alt': 'Hi', 'media_id': 'image'},
      };
      Object? canonical(Object? value) {
        if (value is Map<String, dynamic>) {
          final keys = value.keys.toList()..sort();
          return {for (final key in keys) key: canonical(value[key])};
        }
        if (value is List) return value.map(canonical).toList();
        return value;
      }

      Json pack(int revision) {
        final items = [
          {
            'id': 'sample',
            'revision': revision,
            'hsk_level': 4,
            'title': 'Demo',
            'words': [word],
            'version': 0,
            'draft': null,
            'score': null,
          },
        ];
        return {
          'format_version': 1,
          'level': 4,
          'items': items,
          'version': sha256
              .convert(utf8.encode(jsonEncode(canonical(items))))
              .toString(),
        };
      }

      bool corrupt = false;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/offline')) {
          return reply({
            'mime': 'image/webp',
            'data': base64Encode(bytes),
            'sha256': corrupt ? 'bad' : sha256.convert(bytes).toString(),
          });
        }
        return reply(pack(corrupt ? 2 : 1));
      });
      final store = VocabularyOfflineStore(
        owner: 'image-user',
        api: api(client),
      );
      expect((await store.download(4)).single.revision, 1);
      expect((await store.readImages(4))['image'], bytes);
      corrupt = true;
      await expectLater(store.download(4), throwsFormatException);
      expect((await store.read(4)).single.revision, 1);
      expect((await store.readImages(4))['image'], bytes);
      await store.remove(4);
      expect(await store.readImages(4), isEmpty);
      client.close();
    },
  );
  testWidgets('placement recommends HSK without changing account settings', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return reply({
          'version': 'abc',
          'questions': [
            {
              'entry_id': 'word',
              'level': 4,
              'hanzi': '安排',
              'options': ['sắp xếp', 'học', 'ăn', 'ngủ'],
            },
          ],
        });
      }
      expect((jsonDecode(request.body) as Json)['answers'], [0]);
      return reply({
        'recommended_level': 4,
        'levels': [
          {'level': 4, 'correct': 1, 'total': 1},
        ],
      });
    });
    int? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VocabularyPlacement(
              api: api(client),
              onLevel: (value) => chosen = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('sắp xếp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiếp theo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem kết quả'));
    await tester.pumpAndSettle();
    expect(find.text('Gợi ý HSK 4'), findsOneWidget);
    expect(chosen, isNull);
    await tester.tap(find.text('Xem bài học gợi ý'));
    expect(chosen, 4);
    client.close();
  });
  testWidgets(
    'admin reopens completed package without obscured ink assertion',
    (tester) async {
      final client = MockClient((request) async {
        final summary = {
          'id': 'batch',
          'package_key': 'demo',
          'version': '1',
          'status': 'completed',
        };
        if (request.url.path.endsWith('/batch')) {
          return reply({
            ...summary,
            'hash': 'abc',
            'items': [
              {
                'external_id': 'item',
                'kind': 'word',
                'errors': [],
                'change': 'new',
                'revision_id': 'revision',
              },
            ],
            'payload': {
              'package_key': 'demo',
              'version': '1',
              'items': [
                {
                  'kind': 'word',
                  'external_id': 'item',
                  'content': {
                    'hanzi': '你好',
                    'reading_key': 'ni3hao3',
                    'content': {
                      'pinyin_display': 'nǐ hǎo',
                      'vietnamese': 'xin chào',
                    },
                  },
                },
              ],
            },
          });
        }
        return reply({
          'items': [summary],
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineAdminPackages(api: api(client)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('demo · v1'));
      await tester.pumpAndSettle();
      expect(find.text('Đã nhập bản nháp'), findsOneWidget);
      expect(tester.takeException(), isNull);
      client.close();
    },
  );
  testWidgets('vocabulary recording requires consent before server upload', (
    tester,
  ) async {
    var uploads = 0;
    final player = FakePlayer();
    final client = MockClient((request) async {
      uploads++;
      expect(request.url.path, '/v1/study/vocabulary/one/transcriptions');
      expect(
        utf8.decode(request.bodyBytes, allowMalformed: true),
        contains('accepted'),
      );
      return reply({
        'transcript': '你好',
        'reference': '你好',
        'matches': true,
        'feedback_type': 'transcript_match',
      });
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          practiceRecorderFactoryProvider.overrideWithValue(FakeRecorder.new),
          practicePlayerFactoryProvider.overrideWithValue(() => player),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VocabularySpeechPractice(
                word: const PathWord(
                  'one',
                  '你好',
                  'nǐ hǎo',
                  'xin chào',
                  '你好！',
                  'Xin chào!',
                ),
                api: api(client),
                soundEnabled: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Ghi âm / ghi lại'));
    await tester.tap(find.text('Ghi âm / ghi lại'));
    await tester.pump();
    await tester.ensureVisible(find.text('Dừng ghi âm'));
    await tester.tap(find.text('Dừng ghi âm'));
    await tester.pumpAndSettle();
    expect(uploads, 0);
    await tester.ensureVisible(find.text('Nghe bản thu'));
    await tester.tap(find.text('Nghe bản thu'));
    await tester.pumpAndSettle();
    expect(player.loaded, isNotNull);
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.tap(consent);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Đối chiếu bản thu'));
    await tester.tap(find.text('Đối chiếu bản thu'));
    await tester.pumpAndSettle();
    expect(uploads, 1);
    expect(
      find.text('Bản chép lời khớp mẫu'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(' | '),
    );
    client.close();
  });
  testWidgets('coach offers a grounded practice question and feedback', (
    tester,
  ) async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Json;
      expect(body['mode'], 'practice');
      expect(body['entry_ids'], ['one', 'two']);
      return reply({
        'output': {
          'summary_vi': 'Ôn lại lời chào.',
          'examples': [],
          'exercise': {
            'entry_id': 'one',
            'hanzi': '你好',
            'options': ['cảm ơn', 'xin chào'],
            'correct_index': 1,
          },
        },
        'generated': true,
        'model': 'test',
        'provider': 'gemini',
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VocabularyCoachScreen(
              api: api(client),
              words: const [
                PathWord('one', '你好', 'nǐ hǎo', 'xin chào', '你好！', 'Xin chào!'),
                PathWord('two', '谢谢', 'xièxie', 'cảm ơn', '谢谢！', 'Cảm ơn!'),
              ],
              level: 1,
              soundEnabled: false,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Gợi ý luyện'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hỏi trợ giảng'));
    await tester.tap(find.text('Hỏi trợ giảng'));
    await tester.pumpAndSettle();
    expect(find.text('Luyện ngay: 你好 có nghĩa là gì?'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'xin chào'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'xin chào'));
    await tester.pumpAndSettle();
    expect(find.text('Chính xác!'), findsOneWidget);
    client.close();
  });
  testWidgets('coach displays validated answer and permits correction text', (
    tester,
  ) async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Json;
      expect(body['mode'], 'correct');
      expect(body['text'], '我安排会议');
      return reply({
        'output': {
          'summary_vi': 'Câu rõ nghĩa.',
          'examples': [],
          'correction': {
            'original': '我安排会议',
            'suggestion': '我安排了会议。',
            'explanation_vi': 'Thêm trợ từ.',
          },
        },
        'generated': true,
        'provider': 'gemini',
        'model': 'test',
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VocabularyCoachScreen(
              api: api(client),
              words: const [
                PathWord(
                  'one',
                  '安排',
                  'ānpái',
                  'sắp xếp',
                  '我安排了会议。',
                  'Tôi đã sắp xếp cuộc họp.',
                ),
              ],
              level: 4,
              soundEnabled: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sửa câu'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '我安排会议');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hỏi trợ giảng'));
    await tester.tap(find.text('Hỏi trợ giảng'));
    await tester.pumpAndSettle();
    expect(find.text('Câu rõ nghĩa.'), findsOneWidget);
    expect(find.text('Gợi ý: 我安排了会议。'), findsOneWidget);
    client.close();
  });
}
