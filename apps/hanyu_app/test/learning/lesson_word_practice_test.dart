import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_word_practice.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/path_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const greeting = PathWord(
  'hello',
  '你好',
  'nǐ hǎo',
  'xin chào',
  '你好，我叫小明。',
  'Xin chào, tôi tên là Tiểu Minh.',
);
const myself = PathWord('me', '我', 'wǒ', 'tôi', '', '');
const polite = PathWord('polite', '您好', 'nín hǎo', 'xin chào', '', '');

Future<void> launch(
  WidgetTester tester, {
  required List<PathWord> words,
  bool sound = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 740);
  tester.view.padding = const FakeViewPadding(bottom: 24);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.learner,
      darkTheme: AppTheme.learnerDark,
      themeMode: ThemeMode.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Scaffold(
        body: LessonWordPracticeButton(words: words, soundEnabled: sound),
      ),
    ),
  );
  await tap(tester, 'Học bằng flashcard');
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('three modes retain progress and give feedback', (tester) async {
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final spoken = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguages') return ['zh-CN'];
      if (call.method == 'speak') spoken.add(call.arguments);
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await launch(tester, words: [greeting, myself]);
    expect(find.text('Mặt trước'), findsOneWidget);
    expect(find.textContaining('xin chào'), findsNothing);
    await tap(tester, 'Lật thẻ');
    expect(find.text('nǐ hǎo'), findsOneWidget);
    expect(find.text('xin chào'), findsOneWidget);
    expect(find.text('Ví dụ'), findsOneWidget);
    final next = find.text('Thẻ tiếp theo');
    final footerPosition = tester.getCenter(next);
    expect(footerPosition.dy, inExclusiveRange(650, 716));
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -280),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(next), footerPosition);
    await tap(tester, 'Thẻ tiếp theo');

    await tap(tester, 'Nghe chọn chữ');
    final audio = find.byTooltip('Nghe từ');
    await tester.ensureVisible(audio);
    await tester.tap(audio);
    await tester.pumpAndSettle();
    expect(spoken, ['你好']);
    expect(find.textContaining('nǐ hǎo'), findsNothing);
    await tap(tester, '你好');
    expect(find.text('Chính xác'), findsOneWidget);

    await tap(tester, 'Đoán nghĩa');
    await tap(tester, 'tôi');
    expect(find.text('Chưa đúng. Đáp án là xin chào.'), findsOneWidget);
    expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    final quizNext = find.text('Câu tiếp theo');
    final quizFooterPosition = tester.getCenter(quizNext);
    expect(quizFooterPosition.dy, inExclusiveRange(650, 716));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 280));
    await tester.pumpAndSettle();
    expect(tester.getCenter(quizNext), quizFooterPosition);
    await tap(tester, 'Câu tiếp theo');
    await tap(tester, 'tôi');
    await tap(tester, 'Xem kết quả');
    expect(find.text('Hoàn thành lượt luyện'), findsOneWidget);
    expect(find.text('Câu trả lời đúng'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('1 câu chưa đúng'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .5,
    );
    expect(find.text('Xem lại câu sai'), findsOneWidget);
    expect(find.text('Bạn chọn tôi'), findsOneWidget);
    expect(find.text('Đáp án xin chào'), findsOneWidget);
    expect(find.text('我'), findsNothing);
    final retryMissed = find.text('Luyện câu sai');
    final closeResult = find.text('Đóng phần luyện');
    expect(tester.getCenter(retryMissed).dy, greaterThan(565));
    expect(
      tester.getCenter(closeResult).dy,
      greaterThan(tester.getCenter(retryMissed).dy),
    );

    await tap(tester, 'Luyện câu sai');
    expect(find.text('Luyện lại câu sai'), findsOneWidget);
    expect(find.text('Câu 1/1'), findsOneWidget);
    expect(find.text('你好'), findsOneWidget);
    await tap(tester, 'tôi');
    await tap(tester, 'Xem kết quả');
    expect(find.text('0/1'), findsOneWidget);
    await tap(tester, 'Luyện câu sai');
    expect(find.text('Câu 1/1'), findsOneWidget);
    await tap(tester, 'xin chào');
    await tap(tester, 'Xem kết quả');
    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('Luyện câu sai'), findsNothing);
    await tap(tester, 'Về kết quả ban đầu');
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('Bạn chọn tôi'), findsOneWidget);
    await tap(tester, 'Luyện lại tất cả');
    expect(find.text('Câu 1/2'), findsOneWidget);

    await tap(tester, 'Nghe chọn chữ');
    expect(find.text('Chính xác'), findsOneWidget);
    await tap(tester, 'Câu tiếp theo');
    await tap(tester, '你好');
    await tap(tester, 'Xem kết quả');
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('Bạn chọn 你好'), findsOneWidget);
    expect(find.text('Đáp án 我'), findsOneWidget);
    expect(find.text('wǒ · tôi'), findsOneWidget);
    await tap(tester, 'Luyện câu sai');
    expect(find.text('Câu 1/1'), findsOneWidget);
    final retryAudio = find.byTooltip('Nghe từ');
    await tester.ensureVisible(retryAudio);
    await tester.tap(retryAudio);
    await tester.pumpAndSettle();
    expect(spoken, ['你好', '我']);
    await tap(tester, '我');
    await tap(tester, 'Xem kết quả');
    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('Xem lại câu sai'), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      1,
    );
    await tap(tester, 'Về kết quả ban đầu');
    expect(find.text('Bạn chọn 你好'), findsOneWidget);

    await tap(tester, 'Flashcard');
    expect(find.text('Từ 2/2'), findsOneWidget);
    await tap(tester, 'Lật thẻ');
    await tap(tester, 'Xem kết quả');
    expect(find.text('Thẻ đã xem'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Câu trả lời đúng'), findsNothing);
    await tap(tester, 'Đóng phần luyện');
    expect(find.text('Học bằng flashcard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'muted listening gives a way out and avoids ambiguous meaning quiz',
    (tester) async {
      await launch(tester, words: [greeting, polite], sound: false);
      expect(find.text('Đoán nghĩa'), findsNothing);
      await tap(tester, 'Nghe chọn chữ');
      expect(find.textContaining('Bật Âm thanh bài học'), findsOneWidget);
      expect(find.byTooltip('Nghe từ'), findsNothing);
      expect(find.text('您好'), findsNothing);
      await tap(tester, 'Flashcard');
      expect(find.text('Lật thẻ'), findsOneWidget);
    },
  );
}
