import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_mistake_book.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/lesson_mistake.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/data/lesson_mistake_store.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_mistake_scope.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_word_practice.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/path_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const words = [
  PathWord('hello', '你好', 'nǐ hǎo', 'xin chào', '', ''),
  PathWord('me', '我', 'wǒ', 'tôi', '', ''),
];

void main() {
  setUp(() {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
  });

  test('lesson revision and legacy records resolve independently', () async {
    final store = LessonMistakeStore('owner');
    LessonMistake mistake(String? revision) => LessonMistake(
      revisionKey: revision,
      kind: LessonMistakeKind.meaning,
      word: words.first,
      options: const ['xin chào', 'tôi'],
      chosen: 'tôi',
      correct: 'xin chào',
      at: DateTime.now().toUtc(),
    );
    for (final revision in [null, 'hello:v1', 'hello:v2']) {
      await store.save(mistake(revision));
    }
    await store.resolve(mistake('hello:v2'));
    final entries = await LessonMistakeStore('owner').read();
    expect(entries, hasLength(3));
    expect(
      entries.singleWhere((item) => item.resolved).revisionKey,
      'hello:v2',
    );
    expect(await LessonMistakeStore('second').read(), isEmpty);
  });

  testWidgets(
    'mistakes survive leaving an unfinished exercise and reopening under the same account',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);

      Future<void> launch(String owner) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.learner,
            darkTheme: AppTheme.learnerDark,
            themeMode: ThemeMode.dark,
            builder: (context, child) => LessonMistakeScope(
              store: LessonMistakeStore(owner),
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    const LessonWordPracticeButton(
                      words: words,
                      soundEnabled: true,
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('Sổ lỗi cá nhân')),
                            body: const SingleChildScrollView(
                              padding: EdgeInsets.all(20),
                              child: LessonMistakeBook(soundEnabled: true),
                            ),
                          ),
                        ),
                      ),
                      child: const Text('Mở sổ lỗi'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(String label, {bool last = false}) async {
        final matches = find.text(label);
        final item = last ? matches.last : matches;
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await launch('account:a');
      await tap('Học bằng flashcard');
      await tap('Đoán nghĩa');
      await tap('tôi');
      await tap('Nghe chọn chữ');
      await tap('我');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await launch('account:b');
      await tap('Mở sổ lỗi');
      expect(find.textContaining('sẽ tự lưu ở đây'), findsOneWidget);
      expect(find.text('Luyện lỗi đoán nghĩa'), findsNothing);

      await launch('account:a');
      await tap('Mở sổ lỗi');
      expect(find.text('Luyện lỗi nghe chọn chữ'), findsOneWidget);
      expect(find.text('Luyện lỗi đoán nghĩa'), findsOneWidget);
      await tap('你好', last: true);
      expect(find.text('Bạn chọn tôi'), findsOneWidget);
      expect(find.text('Đáp án xin chào'), findsOneWidget);
      await tap('Luyện câu này');
      expect(find.text('Câu 1/1'), findsOneWidget);
      expect(find.text('tôi'), findsOneWidget);
      await tap('xin chào');
      await tap('Xem kết quả');
      expect(find.text('1/1'), findsOneWidget);
      await tap('Về sổ lỗi');
      expect(find.text('Luyện lỗi đoán nghĩa'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('duplicate mistakes update the selected answer without dropping other modes', () async {
    LessonMistake miss(LessonMistakeKind kind, String chosen) => LessonMistake(
      kind: kind,
      word: words.first,
      options: kind == LessonMistakeKind.meaning
          ? ['xin chào', 'tôi', 'bạn']
          : ['你好', '我'],
      chosen: chosen,
      correct: kind == LessonMistakeKind.meaning ? 'xin chào' : '你好',
      at: DateTime.utc(2026, 12, 11, chosen == 'bạn' ? 2 : 1),
    );
    await Future.wait([
      LessonMistakeStore('account:a')
          .save(miss(LessonMistakeKind.meaning, 'tôi')),
      LessonMistakeStore('account:a')
          .save(miss(LessonMistakeKind.listening, '我')),
      LessonMistakeStore('account:a')
          .save(miss(LessonMistakeKind.meaning, 'bạn')),
    ]);
    final restored = await LessonMistakeStore('account:a').read();
    expect(restored.map((row) => row.chosen), ['bạn', '我']);
    expect(await LessonMistakeStore('account:b').read(), isEmpty);
  });
}
