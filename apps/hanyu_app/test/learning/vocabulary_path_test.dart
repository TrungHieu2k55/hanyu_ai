import 'package:flutter/material.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/path_screens.dart';
import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:doanchuyennganh2/core/local/drift_local_repository.dart';
import 'package:doanchuyennganh2/core/local/local_database.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/path_models.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/data/path_repositories.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('empty online HSK 6 catalog opens isolated lessons', (
    tester,
  ) async {
    var requests = 0;
    final api = LearnerApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/study/vocabulary-path');
        return http.Response(
          '{"items":[],"history":[],"resume":null}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
      accessToken: () => 'token',
      refreshToken: (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VocabularyPathCatalog(
              repository: OnlinePathRepository(api, owner: 'a'),
              soundEnabled: false,
              targetLevel: 6,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Học thử HSK 6'));
    await tester.pumpAndSettle();
    final title = find.text('Thi cử và học bổng');
    await tester.ensureVisible(title);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('报考'), findsOneWidget);
    expect(find.text('Lưu vào bộ ôn'), findsNothing);
    expect(requests, 1);
  });

  test(
    'dev samples resume by account without writing to online review',
    () async {
      final a = DevPathRepository('alice');
      final b = DevPathRepository('bob');
      final lesson = (await a.catalog()).lessons.last;
      await a.save(lesson, 0, const PathDraft('words', 6), 'save');
      final reopened = DevPathRepository('alice');
      expect((await reopened.catalog()).resume, lesson.id);
      expect((await reopened.lesson(lesson.id)).progress.draft!.index, 6);
      expect((await b.catalog()).resume, isNull);
      await expectLater(
        a.saveWord(lesson, lesson.words.first),
        throwsA(isA<PathError>()),
      );
    },
  );

  test(
    'bài dở tồn tại sau đóng app và nộp cùng khóa không chấm hai lần',
    () async {
      final directory = await Directory.systemTemp.createTemp('hanyu-path-');
      final file = File('${directory.path}/learn.sqlite');
      addTearDown(() => directory.delete(recursive: true));
      var storage = DriftLocalRepository(LocalDatabase(NativeDatabase(file)));
      var repository = LocalPathRepository(storage);
      final catalog = await repository.catalog();
      expect(catalog.lessons, hasLength(19));
      for (var level = 1; level <= 6; level++) {
        expect(
          catalog.lessons.where((lesson) => lesson.level == level).length,
          greaterThanOrEqualTo(3),
        );
      }
      expect(catalog.lessons.map((lesson) => lesson.level).toSet(), {
        1,
        2,
        3,
        4,
        5,
        6,
      });
      for (final lesson in catalog.lessons) {
        expect(lesson.wordCount, 10);
        expect(lesson.questions, hasLength(5));
        expect(lesson.sample, isTrue);
        expect(lesson.words.map((word) => word.hanzi).toSet(), hasLength(10));
        for (final word in lesson.words) {
          expect(word.pinyin.trim(), isNotEmpty);
          expect(word.meaning.trim(), isNotEmpty);
          expect(word.translation.trim(), isNotEmpty);
          if (word.id.startsWith('hsk-')) {
            expect(word.example, contains(word.hanzi));
          }
        }
      }
      expect(catalog.lessons.expand((lesson) => lesson.words), hasLength(190));
      final item = catalog.lessons.first;
      final family = catalog.lessons[1];
      final levelSix = catalog.lessons.last;
      await repository.saveWord(item, item.words.first);
      final snapshot = await storage.load();
      expect(
        snapshot.words.singleWhere((word) => word.entry.id == '1').saved,
        isTrue,
      );

      expect(item.wordCount, 10);
      expect(catalog.resume, isNull);
      await repository.save(item, 0, const PathDraft('words', 3), 'move');
      await repository.save(family, 0, const PathDraft('words', 5), 'family');
      expect((await repository.catalog()).resume, family.id);
      await repository.save(
        levelSix,
        0,
        const PathDraft('words', 2),
        'hsk-six',
      );
      expect((await repository.catalog()).resume, levelSix.id);
      await storage.close();

      storage = DriftLocalRepository(LocalDatabase(NativeDatabase(file)));
      addTearDown(storage.close);
      repository = LocalPathRepository(storage);
      final restored = await repository.lesson(item.id);
      expect((await repository.catalog()).resume, levelSix.id);
      expect((await repository.lesson(levelSix.id)).progress.draft!.index, 2);
      expect(restored.progress.draft!.index, 3);
      expect((await repository.lesson(family.id)).progress.draft!.index, 5);
      await expectLater(
        repository.save(item, 0, const PathDraft('words', 4), 'stale'),
        throwsA(isA<PathError>()),
      );

      const answers = [1, 2, 3, 0, 1];
      final quiz = await repository.save(
        item,
        1,
        const PathDraft('quiz', 4, answers),
        'quiz',
      );
      final score = await repository.submit(
        item,
        quiz.version,
        answers,
        'submit',
      );
      final replay = await repository.submit(
        item,
        quiz.version,
        answers,
        'submit',
      );
      expect(score.score, 5);
      expect(score.draft, isNull);
      expect(score.assessment, hasLength(5));
      expect(score.assessment.every((item) => item.isCorrect), isTrue);
      expect(
        (await repository.lesson(item.id)).progress.assessment,
        hasLength(5),
      );
      expect(replay.version, score.version);
      expect((await repository.catalog()).resume, family.id);
      expect((await repository.lesson(family.id)).progress.score, isNull);
    },
  );

  test(
    'mất mạng giữ thao tác theo tài khoản và retry dùng cùng khóa',
    () async {
      final prefs = _PathPrefs();
      var failed = true;
      final keys = <String>[];
      final api = LearnerApi(
        origin: Uri.parse('https://example.test'),
        client: MockClient((request) async {
          keys.add(request.headers['idempotency-key']!);
          if (failed) throw http.ClientException('offline');
          return http.Response(
            '{"version":1,"draft":{"stage":"words","index":2,"answers":[]},"score":null}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
        accessToken: () => 'token',
        refreshToken: (_) async => null,
      );
      final first = OnlinePathRepository(api, owner: 'a', preferences: prefs);
      const lesson = PathLesson(
        id: 'test',
        revision: 1,
        level: 1,
        title: 'Test',
        wordCount: 10,
        progress: PathProgress(),
      );
      await expectLater(
        first.save(lesson, 0, const PathDraft('words', 2), 'same-key'),
        throwsA(isA<PathError>()),
      );
      final reopened = OnlinePathRepository(
        api,
        owner: 'a',
        preferences: prefs,
      );
      final stranger = OnlinePathRepository(
        api,
        owner: 'b',
        preferences: prefs,
      );
      expect(await stranger.pending('test'), isNull);
      final pending = await reopened.pending('test');
      expect(pending!.draft!.index, 2);
      failed = false;
      expect((await reopened.retryPending('test', pending)).draft!.index, 2);
      expect(keys, ['same-key', 'same-key']);
      expect(await reopened.pending('test'), isNull);
    },
  );
  test('giữ bản nháp từng cấp khi một mục trên thiết bị bị hỏng', () async {
    final prefs = _PathPrefs();
    final api = LearnerApi(
      origin: Uri.parse('https://example.test'),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'items': [
              for (final (id, level) in [('bad', 2), ('four', 4), ('six', 6)])
                {'id': id, 'hsk_level': level, 'revision': 1, 'title': id},
            ],
            'resume': null,
            'history': [],
          }),
          200,
        ),
      ),
      accessToken: () => 'token',
      refreshToken: (_) async => null,
    );
    await prefs.setString('hanyu.online.a.vocabulary-path.bad', '{');
    for (final (id, time) in [('four', 10), ('six', 20)]) {
      await prefs.setString(
        'hanyu.online.a.vocabulary-path.$id',
        jsonEncode({
          'key': id,
          'body': {'revision': 1, 'stage': 'words', 'index': 2, 'answers': []},
          'submission': false,
          'time': time,
        }),
      );
    }
    final repo = OnlinePathRepository(api, owner: 'a', preferences: prefs);
    final catalog = await repo.catalog();
    expect(catalog.resume, 'six');
    expect(catalog.pendingLessonIds, ['six', 'four']);
    expect(prefs.bulkReads, 1);
    expect(prefs.singleReads, 0);
    expect(catalog.resumeForLevel(4)?.id, 'four');
    expect(catalog.resumeForLevel(6)?.id, 'six');
    final other = OnlinePathRepository(api, owner: 'b', preferences: prefs);
    expect((await other.catalog()).resumeForLevel(4), isNull);
  });

  testWidgets('đổi kho dữ liệu không hiện bài dở cũ khi đang tải', (
    tester,
  ) async {
    const previous = PathLesson(
      id: 'old',
      revision: 1,
      level: 4,
      title: 'Bài tài khoản trước',
      wordCount: 10,
      progress: PathProgress(draft: PathDraft('words', 2)),
    );
    const pending = PathLesson(
      id: 'new-four',
      revision: 1,
      level: 4,
      title: 'Bài đang dở HSK 4',
      wordCount: 10,
      progress: PathProgress(),
    );
    const latest = PathLesson(
      id: 'new-six',
      revision: 1,
      level: 6,
      title: 'Bài đang dở HSK 6',
      wordCount: 10,
      progress: PathProgress(),
    );
    Widget entry(PathRepository repo) => MaterialApp(
      home: Scaffold(
        body: VocabularyPathEntry(
          repository: repo,
          targetLevel: 4,
          soundEnabled: false,
        ),
      ),
    );
    await tester.pumpWidget(
      entry(
        _CatalogFixture(
          Future.value(const PathCatalog([previous], resume: 'old')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(previous.title), findsOneWidget);
    final ready = Completer<PathCatalog>();
    await tester.pumpWidget(entry(_CatalogFixture(ready.future)));
    expect(find.textContaining(previous.title), findsNothing);
    expect(find.text('Tiếp tục bài đang học'), findsNothing);
    ready.complete(
      const PathCatalog(
        [pending, latest],
        resume: 'new-six',
        pendingLessonIds: ['new-six', 'new-four'],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(pending.title), findsOneWidget);
    expect(find.textContaining(latest.title), findsNothing);
    expect(find.text('Tiếp tục bài đang học'), findsOneWidget);
  });
  for (final width in [360.0, 768.0]) {
    testWidgets('Home tiếp tục đúng từ đang học ở ${width.toInt()} px', (
      tester,
    ) async {
      final storage = DriftLocalRepository(
        LocalDatabase(NativeDatabase.memory()),
      );
      addTearDown(storage.close);
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final path = LocalPathRepository(storage);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VocabularyPathEntry(
              repository: path,
              targetLevel: 1,
              soundEnabled: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('HSK 1'), findsOneWidget);
      await tester.tap(find.text('Chọn cấp và bài học'));
      await tester.pumpAndSettle();
      for (final (level, title) in const [
        (2, 'Đi lại và du lịch'),
        (3, 'Lên kế hoạch và phối hợp'),
        (4, 'Học tập và công việc'),
        (5, 'Trao đổi và xử lý công việc'),
        (6, 'Công việc và phân tích thông tin'),
      ]) {
        await tester.tap(find.text('HSK $level'));
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
      }
      await tester.tap(find.text('Công việc và phân tích thông tin'));
      await tester.pumpAndSettle();
      expect(find.text('白领'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('HSK 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chào hỏi và làm quen'));
      await tester.pumpAndSettle();
      expect(find.text('Từ 1 / 10'), findsOneWidget);
      await tester.ensureVisible(find.text('Từ tiếp theo'));
      await tester.tap(find.text('Từ tiếp theo'));
      await tester.pumpAndSettle();
      expect(find.text('Từ 2 / 10'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiếp tục bài đang học'));
      await tester.pumpAndSettle();
      expect(find.text('Từ 2 / 10'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _PathPrefs extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};
  final _readCounts = {'single': 0, 'bulk': 0};
  int get singleReads => _readCounts['single']!;
  int get bulkReads => _readCounts['bulk']!;
  @override
  Future<String?> getString(String key) async {
    _readCounts['single'] = singleReads + 1;
    return values[key];
  }

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async {
    _readCounts['bulk'] = bulkReads + 1;
    return {
      for (final entry in values.entries)
        if (allowList == null || allowList.contains(entry.key))
          entry.key: entry.value,
    };
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

class _CatalogFixture extends Fake implements PathRepository {
  _CatalogFixture(this.response);
  final Future<PathCatalog> response;

  @override
  Future<PathCatalog> catalog() => response;

  @override
  Future<PathLesson> lesson(String id) async =>
      (await response).lessons.firstWhere((lesson) => lesson.id == id);
}
