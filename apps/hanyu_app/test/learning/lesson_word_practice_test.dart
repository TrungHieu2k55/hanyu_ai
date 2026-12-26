import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_word_practice.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/domain/path_models.dart';
import 'package:doanchuyennganh2/shared/widgets/pronunciation_button.dart';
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
  Map<String, Uint8List> offlineImages = const {},
  LearnerApi? imageApi,
  Size size = const Size(360, 740),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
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
        body: LessonWordPracticeButton(
          words: words,
          soundEnabled: sound,
          offlineImages: offlineImages,
          imageApi: imageApi,
        ),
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
  for (final width in [390.0, 768.0, 1366.0]) {
    testWidgets('all practice modes adapt at width $width', (tester) async {
      const tea = PathWord(
        'tea',
        '茶',
        'chá',
        'trà',
        '我喝茶。',
        'Tôi uống trà.',
        exampleTokens: ['我', '喝', '茶。'],
        illustration: {'media_id': 'tea-image', 'alt': 'Tách trà'},
      );
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/8xoAAAAASUVORK5CYII=',
      );
      await launch(
        tester,
        words: [tea, greeting, myself],
        size: Size(width, 768),
        offlineImages: {'tea-image': png},
      );
      for (final mode in [
        'Nghe chọn chữ',
        'Đoán nghĩa',
        'Nhập Hán tự',
        'Nhập Pinyin',
        'Điền từ',
        'Ghép cặp',
        'Nhìn hình đoán từ',
        'Ghép câu',
        'Flashcard',
      ]) {
        await tap(tester, mode);
        expect(tester.takeException(), isNull, reason: mode);
      }
    });
  }

  testWidgets('unavailable remote illustration does not enable answers', (
    tester,
  ) async {
    const word = PathWord(
      'tea',
      '茶',
      'chá',
      'trà',
      '',
      '',
      illustration: {'media_id': 'tea-image', 'alt': 'Tách trà'},
    );
    final client = MockClient(
      (_) async => http.Response(
        '{"code":"NOT_FOUND","message":"Ảnh chưa tải được.","retryable":false,"request_id":"test"}',
        404,
      ),
    );
    addTearDown(client.close);
    final api = LearnerApi(
      origin: Uri.parse('https://test.invalid'),
      client: client,
      accessToken: () => 'token',
      refreshToken: (_) async => null,
    );
    await launch(tester, words: [word, myself], imageApi: api);
    await tap(tester, 'Nhìn hình đoán từ');
    expect(find.text('Tải lại ảnh'), findsOneWidget);
    expect(find.text('茶'), findsNothing);
    await tap(tester, 'Đoán nghĩa');
    expect(find.text('Chọn nghĩa tiếng Việt'), findsOneWidget);
  });

  testWidgets('sentence ordering and image practice work on small screen', (
    tester,
  ) async {
    const word = PathWord(
      'tea',
      '茶',
      'chá',
      'trà',
      '我喝茶。',
      'Tôi uống trà.',
      exampleTokens: ['我', '喝', '茶。'],
      illustration: {'media_id': 'tea-image', 'alt': 'Tách trà'},
    );
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/8xoAAAAASUVORK5CYII=',
    );
    await launch(
      tester,
      words: [word, myself],
      offlineImages: {'tea-image': png},
    );
    await tap(tester, 'Ghép câu');
    for (final token in ['我', '喝', '茶。']) {
      final option = find.widgetWithText(OutlinedButton, token);
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
    }
    await tap(tester, 'Kiểm tra đáp án');
    expect(find.text('Chính xác'), findsOneWidget);
    await tap(tester, 'Nhìn hình đoán từ');
    expect(find.text('Nhìn hình và chọn từ'), findsOneWidget);
    await tap(tester, '茶');
    expect(find.text('Chính xác'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('matching grades several pairs and supports wrong-only retry', (
    tester,
  ) async {
    await launch(tester, words: [greeting, myself]);
    await tap(tester, 'Ghép cặp');
    await tap(tester, '你好');
    await tap(tester, 'tôi');
    await tap(tester, '我');
    await tap(tester, 'xin chào');
    await tap(tester, 'Kiểm tra cặp từ');
    expect(find.text('Luyện câu sai'), findsOneWidget);
    await tap(tester, 'Luyện câu sai');
    await tap(tester, '你好');
    await tap(tester, 'xin chào');
    await tap(tester, '我');
    await tap(tester, 'tôi');
    await tap(tester, 'Kiểm tra cặp từ');
    expect(find.text('Luyện lại'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active recall and fill-in validate user answers', (
    tester,
  ) async {
    await launch(tester, words: [greeting, myself]);
    await tap(tester, 'Nhập Hán tự');
    await tester.enterText(find.byType(TextField), '你好');
    await tester.pumpAndSettle();
    await tap(tester, 'Kiểm tra đáp án');
    expect(find.text('Chính xác'), findsOneWidget);
    await tap(tester, 'Nhập Pinyin');
    await tester.enterText(find.byType(TextField), 'NǏHǍO');
    await tester.pumpAndSettle();
    await tap(tester, 'Kiểm tra đáp án');
    expect(find.text('Chính xác'), findsOneWidget);
    await tap(tester, 'Điền từ');
    expect(find.text('＿＿，我叫小明。'), findsOneWidget);
    await tap(tester, '你好');
    expect(find.text('Chính xác'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
    await tap(tester, 'Nghe phát âm');
    expect(spoken, ['你好']);
    expect(find.text('Mặt trước'), findsOneWidget);
    expect(find.text('nǐ hǎo'), findsNothing);
    expect(find.text('xin chào'), findsNothing);
    expect(find.text('Ví dụ'), findsNothing);
    expect(find.text('Thẻ tiếp theo'), findsNothing);
    spoken.clear();
    await tap(tester, 'Mặt trước');
    expect(find.text('nǐ hǎo'), findsOneWidget);
    expect(find.text('xin chào'), findsOneWidget);
    expect(find.text('Ví dụ'), findsOneWidget);
    await tap(tester, 'xin chào');
    expect(find.text('Mặt trước'), findsOneWidget);
    expect(find.text('Ví dụ'), findsNothing);
    expect(find.text('Thẻ tiếp theo'), findsNothing);
    await tap(tester, '你好');
    final speaker = find.byType(PronunciationButton);
    await tester.ensureVisible(speaker);
    await tester.tap(speaker);
    await tester.pumpAndSettle();
    expect(spoken, contains('你好'));
    expect(find.text('Mặt đáp án'), findsOneWidget);
    spoken.clear();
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
    expect(find.text('Mặt trước'), findsOneWidget);
    expect(find.text('Thẻ tiếp theo'), findsNothing);

    await tap(tester, 'Nghe phát âm');
    expect(spoken, ['我']);
    expect(find.text('Mặt trước'), findsOneWidget);
    spoken.clear();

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
    await tap(tester, 'Mặt trước');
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
      expect(find.text('Mặt trước'), findsOneWidget);
    },
  );
}
