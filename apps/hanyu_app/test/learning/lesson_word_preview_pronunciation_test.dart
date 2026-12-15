import 'package:doanchuyennganh2/features/guided_greeting/data/greeting_content.dart';
import 'package:doanchuyennganh2/features/vocabulary_path/presentation/lesson_word_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Home word buttons send the selected Mandarin word on iOS', (
    tester,
  ) async {
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var languages = ['en-US', 'yue-HK', 'zh-CN'];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'getLanguages' ? languages : 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> showPreview({required bool soundEnabled}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LessonWordPreview(
              words: greetingLesson.words,
              soundEnabled: soundEnabled,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> hear(String hanzi) async {
      await tester.tap(find.byTooltip('Nghe phát âm $hanzi'));
      await tester.pumpAndSettle();
    }

    Iterable<Object?> argumentsOf(String method) => calls
        .where((call) => call.method == method)
        .map((call) => call.arguments);

    await showPreview(soundEnabled: true);
    await hear('你好');
    await hear('我');
    expect(argumentsOf('setLanguage'), ['zh-CN', 'zh-CN']);
    expect(argumentsOf('speak'), ['你好', '我']);

    languages = ['en-US', 'yue-HK'];
    await hear('你好');
    expect(
      find.textContaining('Hãy thêm giọng tiếng Quan thoại'),
      findsOneWidget,
    );
    expect(argumentsOf('speak'), ['你好', '我']);

    await showPreview(soundEnabled: false);
    await hear('我');
    expect(find.textContaining('Bật Âm thanh bài học'), findsOneWidget);
    expect(argumentsOf('getLanguages'), hasLength(3));
    expect(argumentsOf('speak'), ['你好', '我']);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
