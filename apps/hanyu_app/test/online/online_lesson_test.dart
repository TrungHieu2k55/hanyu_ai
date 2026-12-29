import 'dart:convert';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/features/extended_learning/online/online_study.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Json _lesson(String id, String kind, String title, Json exercise) => {
  'id': id,
  'revision': 1,
  'kind': kind,
  'hsk_level': 1,
  'title': title,
  'explanation': 'Đặt 吗 cuối câu trần thuật để tạo câu hỏi có hoặc không.',
  'exercise': exercise,
};

List<Json> _options(List<String> texts) => [
  for (final (index, text) in texts.indexed) {'id': '$index', 'text': text},
];

final _lessons = [
  _lesson('order', 'sentence_order', 'Ghép câu đi học', {
    'prompt': 'Xếp thành câu «Tôi đi đến trường».',
    'options': _options(['学校', '去', '我']),
  }),
  _lesson('grammar', 'grammar', 'Câu hỏi với 吗', {
    'prompt': 'Câu nào hỏi «Bạn là học sinh à?»',
    'options': _options(['我是学生。', '你是学生吗？']),
  }),
  _lesson('tones', 'pinyin', 'Bốn thanh điệu với ma', {
    'prompt': 'Âm nào mang thanh 3?',
    'options': _options(['mā', 'má', 'mǎ', 'mà']),
  }),
  _lesson('speak', 'pronunciation', 'Nói một câu tự giới thiệu', {
    'prompt': 'Nói câu mẫu.',
    'reference_text': '你好，我叫小明。',
    'reference_pinyin': 'Nǐ hǎo, wǒ jiào Xiǎomíng.',
  }),
];

const _right = {
  'order': ['2', '1', '0'],
  'grammar': '1',
  'tones': '2',
  'speak': '你好我叫小明',
};

void main() {
  late List<(String, Object?)> sent;

  Future<void> open(
    WidgetTester tester,
    String title, {
    double text = 1,
    bool dark = false,
  }) async {
    sent = [];
    final client = MockClient((request) async {
      final path = request.url.path;
      final Json body;
      if (path == '/v1/study/lessons') {
        body = {'items': _lessons};
      } else if (path.endsWith('/attempts')) {
        final id = path.split('/')[4];
        final answer = (jsonDecode(request.body) as Json)['answer'];
        sent.add((id, answer));
        final correct = jsonEncode(answer) == jsonEncode(_right[id]);
        body = {'correct': correct, 'feedback': 'Nhận xét bài $id.'};
      } else {
        body = _lessons.firstWhere((row) => path.endsWith('/${row['id']}'));
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    });
    addTearDown(client.close);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.learnerDark : AppTheme.learner,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnlineLessonCatalog(
                api: LearnerApi(
                  origin: Uri.parse('https://test.invalid'),
                  client: client,
                  accessToken: () => 'token',
                  refreshToken: (_) async => null,
                ),
                soundEnabled: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'words go in and out of the sentence, then the next lesson opens',
    (tester) async {
      await open(tester, 'Ghép câu đi học');
      final submit = find.widgetWithText(FilledButton, 'Nộp câu trả lời');
      await tap(tester, '去');
      await tap(tester, '我');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tap(tester, '去');
      await tap(tester, '去');
      await tap(tester, '学校');
      await tap(tester, 'Nộp câu trả lời');
      expect(sent.single.$2, ['2', '1', '0']);
      expect(find.text('Đúng'), findsOneWidget);
      expect(find.text('Nhận xét bài order.'), findsOneWidget);

      await tap(tester, 'Bài tiếp theo');
      expect(find.text('Câu nào hỏi «Bạn là học sinh à?»'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('4 bài học'), findsOneWidget);
    },
  );

  testWidgets('a wrong answer is locked until the learner tries again', (
    tester,
  ) async {
    await open(tester, 'Câu hỏi với 吗');
    await tap(tester, '我是学生。');
    await tap(tester, 'Nộp câu trả lời');
    expect(find.text('Chưa đúng'), findsOneWidget);
    await tap(tester, '你是学生吗？');
    expect(find.text('Chưa đúng'), findsOneWidget);
    await tap(tester, 'Làm lại');
    expect(find.text('Chưa đúng'), findsNothing);
    await tap(tester, '你是学生吗？');
    await tap(tester, 'Nộp câu trả lời');
    expect(sent, [('grammar', '0'), ('grammar', '1')]);
    expect(find.text('Đúng'), findsOneWidget);
  });

  testWidgets('each tone has its own sound button', (tester) async {
    await open(tester, 'Bốn thanh điệu với ma');
    expect(find.text('Nghe'), findsNWidgets(4));
    expect(find.text('Nghe bài học'), findsNothing);
  });

  for (final lesson in _lessons) {
    testWidgets('${lesson['kind']} fits a narrow screen with large text', (
      tester,
    ) async {
      await open(tester, lesson['title'] as String, text: 1.6, dark: true);
      expect(find.text('Ghi nhớ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the last lesson ends back in the list', (tester) async {
    await open(tester, 'Nói một câu tự giới thiệu');
    await tester.enterText(find.byType(TextField).last, '你好我叫小明');
    await tester.pump();
    await tap(tester, 'Nộp câu trả lời');
    await tap(tester, 'Xong');
    expect(find.text('4 bài học'), findsOneWidget);
  });
}
