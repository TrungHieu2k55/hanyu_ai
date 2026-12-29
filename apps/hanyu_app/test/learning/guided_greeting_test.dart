import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/local/drift_local_repository.dart';
import 'package:doanchuyennganh2/core/local/local_database.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/data/local_path_content.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/data/path_repositories.dart';
import 'package:drift/native.dart';
import 'package:doanchuyennganh2/features/guided_greeting/online/online_guided_greeting.dart';
import 'package:doanchuyennganh2/features/guided_greeting/data/greeting_content.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:doanchuyennganh2/features/guided_greeting/domain/greeting_progress.dart';
import 'package:doanchuyennganh2/features/guided_greeting/data/greeting_store.dart';
import 'package:doanchuyennganh2/features/guided_greeting/presentation/guided_greeting_config.dart';
import 'package:doanchuyennganh2/features/guided_greeting/data/hsk4_content.dart';
import 'package:doanchuyennganh2/features/guided_greeting/presentation/greeting_screen.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/path_models.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/path_screens.dart';
import 'package:doanchuyennganh2/features/practice/presentation/recording_controls.dart';
import 'package:doanchuyennganh2/core/media/practice_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/tap_text.dart';
import '../practice/local_practice_ui_test.dart' show FakePlayer, FakeRecorder;

class EmptyPathCatalog extends Fake implements PathRepository {
  @override
  Future<PathCatalog> catalog() async => const PathCatalog([]);
}

class MemoryPreferences extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }
}

Future<void> showEntry(
  WidgetTester tester,
  GuidedGreetingConfig config, {
  bool denied = false,
  FakePlayer? player,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (player != null)
          practicePlayerFactoryProvider.overrideWithValue(() => player),
        practiceRecorderFactoryProvider.overrideWithValue(
          () => FakeRecorder()..denied = denied,
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: GuidedGreetingEntry(config: config, soundEnabled: true),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('kiểm tra mẫu tự giới thiệu và tương thích tổng kết cũ', () {
    expect(matchesGreetingIntroduction('你好，我叫安。'), isTrue);
    expect(matchesGreetingIntroduction('我的名字是 Nguyễn An！'), isTrue);
    expect(matchesGreetingIntroduction('我叫。'), isFalse);
    expect(matchesGreetingIntroduction('你叫什么名字？'), isFalse);
    expect(matchesGreetingIntroduction('我叫什么名字'), isFalse);
    expect(matchesGreetingIntroduction('我叫 123'), isFalse);
    final old = GreetingProgress.decode(
      jsonEncode({
        'step': 'summary',
        'index': 0,
        'answers': {'0': 1, '1': 0},
        'practice': 'sample',
      }),
    );
    expect(old.step, GreetingStep.summary);
    expect(old.practice, GreetingPractice.sample);
    expect(old.introResult, isNull);
  });

  testWidgets(
    'gợi ý và bài Gia đình hoạt động khi danh mục API rỗng ở 768 px',
    (tester) async {
      tester.view.physicalSize = const Size(768, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = MemoryPreferences();
      final store = GreetingStore(preferences: prefs);
      await store.save(
        const GreetingProgress(
          step: GreetingStep.intro,
          answers: {0: 1, 1: 1},
          practice: GreetingPractice.sample,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VocabularyPathEntry(
                repository: EmptyPathCatalog(),
                targetLevel: 1,
                soundEnabled: false,
                guided: GuidedGreetingConfig(
                  store: store,
                  saveWord: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tapText(tester, 'Học tiếp bài Chào hỏi');
      expect(find.text(introduction.hanzi), findsNothing);
      await tester.enterText(find.byType(TextField), '我叫。');
      await tapText(tester, 'Kiểm tra câu');
      expect(
        find.text('Hãy kiểm tra câu giới thiệu tên rồi thử lại.'),
        findsOneWidget,
      );
      await tapText(tester, 'Xem gợi ý');
      expect(find.text(introduction.hanzi), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapText(tester, 'Học tiếp bài Chào hỏi');
      expect(find.text(introduction.hanzi), findsOneWidget);
      await tester.enterText(find.byType(TextField), '我叫安。');
      await tapText(tester, 'Kiểm tra câu');
      expect(find.text('Tự giới thiệu · Có gợi ý'), findsOneWidget);
      expect(find.text('tạm biệt · Gợi ý ôn'), findsOneWidget);
      expect(find.text('tên · Gợi ý ôn'), findsOneWidget);
      expect(prefs.values[store.key], isNot(contains('我叫安')));
      await tapText(tester, 'Học bài Gia đình');
      expect(find.text('Gia đình'), findsOneWidget);
      expect(find.text('爸爸'), findsOneWidget);
      expect(find.text('Từ 1/5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('mục tiêu HSK 4 vào thẳng đúng cấp, lưu bước đọc và đổi cấp', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = GreetingStore(
      account: 'hsk4',
      preferences: MemoryPreferences(),
    );
    await store.save(const GreetingProgress(step: GreetingStep.practice));
    final first = guidedHsk4Lessons.first;
    final firstStore = store.forLesson(first);
    final config = GuidedGreetingConfig(store: store, saveWord: (_) async {});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VocabularyPathEntry(
                repository: EmptyPathCatalog(),
                targetLevel: 4,
                soundEnabled: false,
                guided: config,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('HSK 4 · Bài 1'), findsOneWidget);
    expect(find.text('Học tiếp bài Chào hỏi'), findsNothing);
    await tapText(tester, 'Bắt đầu bài Chuẩn bị hồ sơ dự án');
    expect(find.text('HSK 4 · Bước 1/7'), findsOneWidget);
    for (var i = 1; i < first.words.length; i++) {
      await tapText(tester, 'Từ tiếp theo');
    }
    await tapText(tester, 'Sang phần nghe');
    for (final (i, item) in first.listening.indexed) {
      await tapText(tester, item.choices[item.answer]);
      await tapText(tester, 'Xác nhận đáp án');
      await tapText(tester, i == 0 ? 'Câu tiếp theo' : 'Sang phần đọc');
    }
    final reading = first.reading!;
    expect(find.text(reading.passage), findsOneWidget);
    await tapText(tester, reading.choices[1]);
    await tapText(tester, 'Xác nhận đáp án');
    expect((await firstStore.load())!.readingAnswer, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapText(tester, 'Học tiếp bài Chuẩn bị hồ sơ dự án');
    expect(find.text('Đáp án đúng · ${reading.choices.first}'), findsOneWidget);
    await tapText(tester, 'Sang phần nói');
    await tapText(tester, 'Bỏ qua phần nói lại');
    await tapText(tester, 'Luyện theo mẫu');
    final field = find.byType(TextField);
    await tester.ensureVisible(field);
    await tester.enterText(field, first.sample.hanzi);
    await tapText(tester, 'Hoàn thành luyện mẫu');
    await tester.enterText(field, first.sample.hanzi);
    await tapText(tester, 'Kiểm tra câu');
    expect(find.text('Đọc hiểu · 0/1 câu đúng'), findsOneWidget);
    expect(find.text('tham gia · Gợi ý ôn'), findsOneWidget);
    await tapText(tester, 'Học bài Báo cáo thử nghiệm');
    expect(find.text('Báo cáo thử nghiệm'), findsOneWidget);
    final last = guidedHsk4Lessons.last;
    for (var i = 1; i < last.words.length; i++) {
      await tapText(tester, 'Từ tiếp theo');
    }
    await tapText(tester, 'Sang phần nghe');
    for (final (i, item) in last.listening.indexed) {
      await tapText(tester, item.choices[item.answer]);
      await tapText(tester, 'Xác nhận đáp án');
      await tapText(tester, i == 0 ? 'Câu tiếp theo' : 'Sang phần đọc');
    }
    final lastReading = last.reading!;
    await tapText(tester, lastReading.choices[lastReading.answer]);
    await tapText(tester, 'Xác nhận đáp án');
    await tapText(tester, 'Sang phần nói');
    await tapText(tester, 'Bỏ qua phần nói lại');
    await tapText(tester, 'Luyện theo mẫu');
    await tester.ensureVisible(field);
    await tester.enterText(field, last.sample.hanzi);
    await tapText(tester, 'Hoàn thành luyện mẫu');
    await tester.enterText(field, last.sample.hanzi);
    await tapText(tester, 'Kiểm tra câu');
    expect(find.text('Đọc hiểu · 1/1 câu đúng'), findsOneWidget);
    expect(find.text('Hoàn thành cụm học HSK 4'), findsOneWidget);
    await tapText(tester, 'Đóng bài');
    expect(find.text('2/2 bài hoàn thành'), findsOneWidget);
    await tapText(tester, 'Đổi bài');
    expect(find.textContaining('Chưa có bài'), findsNothing);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'HSK 4'))
          .selected,
      isTrue,
    );
    await tapText(tester, 'HSK 1');
    expect(find.text('Học tiếp bài Chào hỏi'), findsOneWidget);
    expect((await store.load())!.step, GreetingStep.practice);
    expect((await firstStore.load())!.step, GreetingStep.summary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tổng kết mở bài Gia đình trong cụm HSK 1 local', (tester) async {
    final store = GreetingStore(preferences: MemoryPreferences());
    await store.save(const GreetingProgress(step: GreetingStep.summary));
    final storage = DriftLocalRepository(
      LocalDatabase(NativeDatabase.memory()),
    );
    addTearDown(storage.close);
    await tester.runAsync(() => storage.load());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VocabularyPathEntry(
              repository: LocalPathRepository(storage),
              targetLevel: 1,
              soundEnabled: false,
              guided: GuidedGreetingConfig(
                store: store,
                saveWord: (_) async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tapText(tester, 'Đổi bài');
    await tapText(tester, 'Xem tổng kết bài Chào hỏi');
    await tester.runAsync(() async {
      await tester.ensureVisible(find.text('Học bài Gia đình'));
      await tester.tap(find.text('Học bài Gia đình'));
    });
    await tester.pumpAndSettle();
    expect(find.text('Gia đình'), findsOneWidget);
    expect(find.text('Chọn cấp HSK'), findsNothing);
  });

  testWidgets(
    'chuỗi HSK 1 tiếp đúng bài, ôn theo lỗi và hoàn thành đủ bốn bài',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = MemoryPreferences();
      final store = GreetingStore(account: 'a', preferences: prefs);
      await store.save(const GreetingProgress(step: GreetingStep.summary));
      final saved = <String>[];
      final config = GuidedGreetingConfig(
        store: store,
        saveWord: (word) async => saved.add(word.hanzi),
      );
      await showEntry(
        tester,
        config,
        textScale: 1.3,
        brightness: Brightness.dark,
      );
      await tapText(tester, 'Bắt đầu bài Gia đình');
      await tapText(tester, 'Từ tiếp theo');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapText(tester, 'Học tiếp bài Gia đình');
      expect(find.text('Từ 2/5'), findsOneWidget);
      const responses = ['这是我妈妈。', '明天下午三点见。', '我想喝茶。'];
      for (final (index, unit) in guidedHsk1Lessons.skip(1).indexed) {
        for (var n = index == 0 ? 1 : 0; n < 4; n++) {
          await tapText(tester, 'Từ tiếp theo');
        }
        await tapText(tester, 'Sang phần nghe');
        expect(find.text(unit.listening.first.line.hanzi), findsNothing);
        await tapText(tester, unit.listening.first.choices[1]);
        await tapText(tester, 'Xác nhận đáp án');
        await tapText(tester, 'Câu tiếp theo');
        final second = unit.listening.last;
        await tapText(tester, second.choices[second.answer]);
        await tapText(tester, 'Xác nhận đáp án');
        await tapText(tester, 'Sang phần nói');
        await tapText(tester, 'Bỏ qua phần nói lại');
        await tapText(tester, 'Luyện theo mẫu');
        final field = find.byType(TextField);
        await tester.ensureVisible(field);
        await tester.enterText(field, responses[index]);
        await tapText(tester, 'Hoàn thành luyện mẫu');
        expect(find.text(unit.sample.hanzi), findsNothing);
        await tester.enterText(field, responses[index]);
        await tapText(tester, 'Kiểm tra câu');
        expect(find.text('Nhiệm vụ · Tự làm'), findsOneWidget);
        expect(find.text('Nghe hiểu · 1/2 câu đúng'), findsOneWidget);
        final reviewWord = unit.words.firstWhere(
          (word) => word.hanzi == unit.listening.first.review.first,
        );
        expect(find.text('${reviewWord.meaning} · Gợi ý ôn'), findsOneWidget);
        await tapText(tester, '${reviewWord.hanzi} · ${reviewWord.pinyin}');
        await tapText(tester, 'Lưu vào bộ ôn');
        expect(
          (await store.forLesson(unit).load())!.step,
          GreetingStep.summary,
        );
        if (index < 2) {
          await tapText(
            tester,
            'Học bài ${guidedHsk1Lessons[index + 2].shortTitle}',
          );
        }
      }
      expect(saved, ['爸爸', '今天', '吃']);
      expect(find.text('Hoàn thành cụm học HSK 1'), findsOneWidget);
      await tapText(tester, 'Đóng bài');
      expect(find.text('Đã hoàn thành 4/4 bài'), findsOneWidget);
      final another = GreetingStore(account: 'b', preferences: prefs);
      for (final lesson in guidedHsk1Lessons) {
        expect(await another.forLesson(lesson).load(), isNull);
      }
      expect(tester.takeException(), isNull);
    },
  );

  test('từ mẫu online chưa công bố dùng bản riêng với cùng khóa lưu', () async {
    final keys = <String?>[];
    final api = LearnerApi(
      origin: Uri.parse('https://test.invalid'),
      accessToken: () => 'test-token',
      refreshToken: (_) async => null,
      client: MockClient((request) async {
        if (request.url.path == '/v1/vocabulary') {
          return http.Response('{"items":[]}', 200);
        }
        expect(request.url.path, '/v1/learning-items');
        keys.add(request.headers['Idempotency-Key']);
        final source = (jsonDecode(request.body) as Map)['source'] as Map;
        expect(source['kind'], 'personal_new');
        expect(source['personal']['hanzi'], '爸爸');
        expect(source['personal']['source'], {'kind': 'manual'});
        return http.Response('{"status":"active"}', 200);
      }),
    );
    final config = onlineGuidedGreeting(api, account: 'a', soundEnabled: false);
    final word = guidedHsk1Lessons[1].words.first;
    await config.saveWord(word);
    await config.saveWord(word);
    expect(keys.first, isNotNull);
    expect(keys, [keys.first, keys.first]);
  });

  test(
    'lưu lại từ mẫu đã gộp khôi phục mục ôn chính, không tạo mục khác',
    () async {
      final calls = <String>[];
      var status = 'archived';
      final api = LearnerApi(
        origin: Uri.parse('https://test.invalid'),
        accessToken: () => 'test-token',
        refreshToken: (_) async => null,
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          final Object body = switch ((request.method, request.url.path)) {
            ('GET', '/v1/vocabulary') => {'items': []},
            ('POST', '/v1/learning-items') => {
              'id': 'personal-item',
              'status': 'merged',
              'merged_into_id': 'main-item',
            },
            ('GET', '/v1/learning-items/main-item') => {
              'id': 'main-item',
              'status': status,
              'version': 7,
            },
            ('PATCH', '/v1/learning-items/main-item') => {'status': 'active'},
            _ => throw StateError(request.url.path),
          };
          if (request.method == 'PATCH') {
            expect(jsonDecode(request.body), {
              'status': 'active',
              'expected_version': 7,
            });
            status = 'active';
          }
          return http.Response(jsonEncode(body), 200);
        }),
      );
      final config = onlineGuidedGreeting(
        api,
        account: 'a',
        soundEnabled: false,
      );
      await config.saveWord(guidedHsk4Lessons.first.words.first);
      expect(calls.last, 'PATCH /v1/learning-items/main-item');
      await config.saveWord(guidedHsk4Lessons.first.words.first);
      expect(calls.last, 'GET /v1/learning-items/main-item');
      expect(calls.where((call) => call.startsWith('PATCH')), hasLength(1));
    },
  );

  test('chỉ lần đầu xong một bài mới tính là đã học hôm nay', () async {
    final prefs = MemoryPreferences();
    final store = GreetingStore(account: 'a', preferences: prefs);
    await store.save(const GreetingProgress(step: GreetingStep.listening));
    expect(await store.finishedLessonToday(), isFalse);
    const done = GreetingProgress(
      step: GreetingStep.summary,
      introResult: GreetingIntroResult.independent,
    );
    await store.save(done);
    expect(await store.finishedLessonToday(), isTrue);
    expect(
      await GreetingStore(
        account: 'b',
        preferences: prefs,
      ).finishedLessonToday(),
      isFalse,
    );
    // Saving the summary again on a later day is not a new lesson.
    await prefs.setString(
      'hanyu.guided.finished-day.v1.account.a',
      '2026-01-01',
    );
    await store.save(done);
    expect(await store.finishedLessonToday(), isFalse);
  });

  test('tiến độ mới tách hồ sơ offline, hai tài khoản và khóa cũ', () async {
    final prefs = MemoryPreferences();
    final local = GreetingStore(preferences: prefs);
    final accountA = GreetingStore(account: 'a', preferences: prefs);
    final accountB = GreetingStore(account: 'b', preferences: prefs);
    await prefs.setString('hanyu.path.old', 'draft');
    await accountA.save(
      const GreetingProgress(
        step: GreetingStep.listening,
        index: 1,
        answers: {0: 1},
      ),
    );
    final roundTrip = await GreetingStore(
      account: 'a',
      preferences: prefs,
    ).load();
    expect(roundTrip!.step, GreetingStep.listening);
    expect(roundTrip.index, 1);
    expect(roundTrip.answers, {0: 1});
    expect(await local.load(), isNull);
    expect(await accountB.load(), isNull);
    expect(await prefs.getString('hanyu.path.old'), 'draft');
  });

  test(
    'online chỉ chọn đúng scenario đã công bố và lưu từ chuẩn qua API',
    () async {
      var hasGreeting = false;
      final savedEntries = <String>{};
      final requests = <String>[];
      final api = LearnerApi(
        origin: Uri.parse('https://test.invalid'),
        accessToken: () => 'test-token',
        refreshToken: (_) async => null,
        client: MockClient((request) async {
          requests.add(request.url.path);
          expect(request.headers['Authorization'], 'Bearer test-token');
          final Object body = switch (request.url.path) {
            '/v1/roleplay/scenarios' => {
              'items': [
                {'id': 'taobao'},
                if (hasGreeting) {'id': 'greetings'},
              ],
            },
            '/v1/roleplay/sessions' => {'id': 'session-42'},
            '/v1/vocabulary' => {
              'items': [
                {
                  'hanzi': '你好',
                  'pinyin': 'nǐ hǎo',
                  'entry_id': 'canonical-hello',
                },
                {'hanzi': '你好呀', 'pinyin': 'nǐ hǎo ya', 'entry_id': 'wrong'},
              ],
            },
            '/v1/learning-items' => {'id': 'item-1'},
            _ => throw StateError(request.url.path),
          };
          if (request.url.path == '/v1/roleplay/sessions') {
            expect(request.headers['Idempotency-Key'], 'greeting-intent');
            expect(jsonDecode(request.body), {
              'scenario_id': 'greetings',
              'hsk_level': 1,
            });
          }
          if (request.url.path == '/v1/learning-items') {
            final json = jsonDecode(request.body) as Map;
            savedEntries.add(json['source']['entry_id'] as String);
          }
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );
      final config = onlineGuidedGreeting(
        api,
        account: 'fixture-account',
        soundEnabled: true,
      );
      expect(await config.startConversation!('greeting-intent'), isNull);
      expect(requests, ['/v1/roleplay/scenarios']);
      hasGreeting = true;
      expect(await config.startConversation!('greeting-intent'), 'session-42');
      await config.saveWord(greetingWords.first);
      await config.saveWord(greetingWords.first);
      expect(savedEntries, {'canonical-hello'});
    },
  );

  test('lưu lại từ qua lộ trình giữ ghi chú và dữ liệu bộ ôn cũ', () async {
    final storage = DriftLocalRepository(
      LocalDatabase(NativeDatabase.memory()),
    );
    addTearDown(storage.close);
    final repository = LocalPathRepository(storage);
    final lesson = await repository.lesson(firstLocalPathLessonId);
    final word = greetingWords.first;
    await repository.saveWord(lesson, word);
    final initial = await storage.load();
    final entry = initial.words.singleWhere(
      (row) => row.entry.hanzi == word.hanzi,
    );
    await storage.saveNote(
      entry.entry.id,
      'Ghi chú đã lưu',
      revision: initial.revision,
      operationId: 'guided-note-fixture',
    );
    final before = await storage.load();
    await repository.saveWord(lesson, word);
    final after = await storage.load();
    expect(
      after.words.where((row) => row.entry.hanzi == word.hanzi),
      hasLength(1),
    );
    expect(after.find(entry.entry.id)!.note, 'Ghi chú đã lưu');
    expect(after.find(entry.entry.id)!.saved, isTrue);
    expect(after.revision, before.revision);
  });

  testWidgets('vào bài từ Lộ trình, Home cập nhật đúng từ đang dở', (
    tester,
  ) async {
    final store = GreetingStore(preferences: MemoryPreferences());
    final config = GuidedGreetingConfig(store: store, saveWord: (_) async {});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VocabularyPathEntry(
              repository: EmptyPathCatalog(),
              targetLevel: 1,
              soundEnabled: false,
              guided: config,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapText(tester, 'Đổi bài');
    await tapText(tester, 'Bắt đầu bài Chào hỏi');
    await tapText(tester, 'Từ tiếp theo');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapText(tester, 'Học tiếp bài Chào hỏi');
    expect(find.text('Từ 2/5'), findsOneWidget);
  });

  testWidgets(
    'bài local chạy tới tổng kết ở 360 px, cỡ chữ 150%, mic bị từ chối',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = MemoryPreferences();
      final store = GreetingStore(preferences: prefs);
      final saved = <String>{};
      final config = GuidedGreetingConfig(
        store: store,
        saveWord: (word) async {
          expect(saved.add(word.hanzi), isTrue);
        },
      );
      await showEntry(
        tester,
        config,
        denied: true,
        textScale: 1.5,
        brightness: Brightness.dark,
      );
      await tapText(tester, 'Bắt đầu bài Chào hỏi');
      await tapText(tester, 'Lưu để ôn');
      expect(saved, {'你好'});
      final savedButton = find.widgetWithText(
        OutlinedButton,
        'Đã lưu vào bộ ôn',
      );
      expect(tester.widget<OutlinedButton>(savedButton).onPressed, isNull);
      for (var index = 0; index < 4; index++) {
        await tapText(tester, 'Từ tiếp theo');
      }
      await tapText(tester, 'Sang phần nghe');
      expect(find.text('你好，我叫小明。'), findsNothing);
      await tapText(tester, 'Tiểu Minh');
      expect(find.text('你好，我叫小明。'), findsNothing);
      await tapText(tester, 'Xác nhận đáp án');
      expect(find.text('你好，我叫小明。'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapText(tester, 'Học tiếp bài Chào hỏi');
      expect(find.text('Chính xác'), findsOneWidget);
      await tapText(tester, 'Câu tiếp theo');
      await tapText(tester, 'Nói lời tạm biệt');
      await tapText(tester, 'Xác nhận đáp án');
      await tapText(tester, 'Sang phần nói');
      expect(find.byType(RecordingControls), findsOneWidget);
      await tapText(tester, 'Ghi âm / ghi lại');
      final input = find.byType(TextField);
      await tester.ensureVisible(input);
      await tester.enterText(input, '你好，我叫安。');
      await tapText(tester, 'Sang phần thực hành');
      await tapText(tester, 'Luyện theo mẫu');
      await tester.ensureVisible(input);
      await tester.enterText(input, '你好，我叫安。');
      await tapText(tester, 'Hoàn thành luyện mẫu');
      expect(find.text(introduction.hanzi), findsNothing);
      await tester.ensureVisible(input);
      await tester.enterText(input, '你好，我叫安。');
      await tapText(tester, 'Kiểm tra câu');
      expect(find.text('Tự giới thiệu · Tự làm'), findsOneWidget);
      expect(find.text('Nghe hiểu · 2/2 câu đúng'), findsOneWidget);
      expect(find.text('Nói lại · Đã nhập câu'), findsOneWidget);
      expect(find.text('Đã luyện theo mẫu'), findsOneWidget);
      await tapText(tester, '我 · wǒ');
      await tapText(tester, 'Lưu vào bộ ôn');
      expect(saved, {'你好', '我'});
      expect(find.text('Đã lưu vào bộ ôn'), findsOneWidget);
      expect(
        await store.load(),
        isA<GreetingProgress>().having(
          (value) => value.step,
          'step',
          GreetingStep.summary,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ghi âm rồi nghe lại trong bài trên bố cục web 768 px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = GreetingStore(preferences: MemoryPreferences());
    await store.save(const GreetingProgress(step: GreetingStep.speaking));
    final player = FakePlayer();
    await showEntry(
      tester,
      GuidedGreetingConfig(store: store, saveWord: (_) async {}),
      player: player,
    );
    await tapText(tester, 'Học tiếp bài Chào hỏi');
    await tapText(tester, 'Ghi âm / ghi lại');
    await tapText(tester, 'Dừng ghi âm');
    await tapText(tester, 'Nghe bản thu');
    expect(player.loaded, isNotEmpty);
    await tapText(tester, 'Sang phần thực hành');
    expect((await store.load())!.speaking, GreetingSpeaking.recorded);
    expect(player.disposed, isTrue);
  });

  testWidgets(
    'mất kết nối AI giữ bước và khóa thử lại, chỉ lượt thành công mới tính AI',
    (tester) async {
      final store = GreetingStore(
        account: 'fixture',
        preferences: MemoryPreferences(),
      );
      await store.save(const GreetingProgress(step: GreetingStep.practice));
      final keys = <String>[];
      var opens = 0;
      final config = GuidedGreetingConfig(
        store: store,
        saveWord: (_) async {},
        startConversation: (key) async {
          keys.add(key);
          if (keys.length == 1) throw StateError('offline');
          return 'session-1';
        },
        openConversation: (_, id) async {
          expect(id, 'session-1');
          opens++;
          return opens == 2;
        },
      );
      await showEntry(tester, config);
      await tapText(tester, 'Học tiếp bài Chào hỏi');
      await tapText(tester, 'Thực hành với AI');
      expect(find.textContaining('Chưa kết nối được'), findsOneWidget);
      expect((await store.load())!.step, GreetingStep.practice);
      await tapText(tester, 'Thực hành với AI');
      expect((await store.load())!.sessionId, 'session-1');
      expect((await store.load())!.practice, isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapText(tester, 'Học tiếp bài Chào hỏi');
      await tapText(tester, 'Mở lại hội thoại AI');
      expect(keys, [keys.first, keys.first]);
      await tapText(tester, 'Bỏ qua tự giới thiệu');
      expect(find.text('Tự giới thiệu · Bỏ qua'), findsOneWidget);
      expect(find.text('Đã thực hành với AI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
