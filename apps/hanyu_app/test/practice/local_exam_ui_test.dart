import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:doanchuyennganh2/app/local/local_app.dart';
import 'package:doanchuyennganh2/app/local/local_providers.dart';
import 'package:doanchuyennganh2/core/local/drift_local_repository.dart';
import 'package:doanchuyennganh2/core/local/local_database.dart';
import 'package:doanchuyennganh2/core/media/practice_media.dart';

class _PreviewPlayer implements PracticePlayer {
  int playCount = 0;
  Uint8List? bytes;

  @override
  Future<void> load(Uint8List input) async => bytes = input;
  @override
  Future<void> play() async => playCount++;
  @override
  Future<void> pause() async {}
  @override
  Future<void> dispose() async {}
  @override
  Stream<bool> get playing => const Stream.empty();
}

Future<void> tapExam(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: text);
}

void main() {
  late DriftLocalRepository repository;
  late DateTime now;
  setUp(() {
    final preferences = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = preferences);
    now = DateTime.utc(2026, 11, 19, 8);
    repository = DriftLocalRepository(
      LocalDatabase(NativeDatabase.memory()),
      clock: () => now,
    );
  });
  tearDown(() => repository.close());
  Future<void> launch(
    WidgetTester tester, {
    double scale = 1.5,
    double width = 360,
    PracticePlayer? player,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localRepositoryProvider.overrideWithValue(repository),
          localClockProvider.overrideWithValue(() => now),
          if (player != null)
            practicePlayerFactoryProvider.overrideWithValue(() => player),
        ],
        child: const LocalHanyuApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openInstructions(WidgetTester tester) async {
    await tapExam(tester, 'Luyện tập');
    await tapExam(tester, 'Thi thử');
    await tapExam(tester, 'Luyện 10 câu đọc · cấp 1');
  }

  testWidgets(
    'draft preview creates no attempt; saved answer and cursor survive app recreation; submit freezes result',
    (tester) async {
      await launch(tester);
      await openInstructions(tester);
      expect((await repository.load()).exams.attempts, isEmpty);
      await tapExam(tester, 'Bắt đầu luyện đọc');
      var attempt = (await repository.load()).exams.attempts.single;
      final deadline = attempt.deadline;
      final correct =
          attempt.questions[0].choices[attempt.questions[0].correct];
      await tapExam(tester, correct);
      expect(find.text('Đáp án đang chọn chưa lưu.'), findsOneWidget);
      expect((await repository.load()).exams.attempts.single.answers, isEmpty);
      await tapExam(tester, 'Rời bài, giữ đáp án đã lưu');
      expect(find.text('Rời khi chưa lưu?'), findsOneWidget);
      await tapExam(tester, 'Ở lại');
      await tapExam(tester, 'Lưu đáp án');
      expect(find.text('Đáp án câu này đã lưu.'), findsOneWidget);
      await tapExam(tester, '2');
      expect(find.text('Luyện đọc · câu 2/10'), findsOneWidget);
      await tapExam(tester, 'Rời bài, giữ đáp án đã lưu');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await launch(tester);
      await tapExam(tester, 'Luyện tập');
      await tapExam(tester, 'Thi thử');
      await tapExam(tester, 'Tiếp tục bài đọc · cấp 1');
      expect(find.text('Luyện đọc · câu 2/10'), findsOneWidget);
      expect(
        (await repository.load()).exams.attempts.single.deadline,
        deadline,
      );
      await tapExam(tester, 'Nộp bài luyện đọc');
      await tapExam(tester, 'Quay lại làm tiếp');
      expect((await repository.load()).exams.attempts.single.done, isFalse);
      await tapExam(tester, 'Nộp bài luyện đọc');
      await tapExam(tester, 'Xác nhận nộp');
      expect(find.text('Kết quả luyện đọc'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Kết quả luyện đọc')).dy,
        greaterThanOrEqualTo(0),
      );
      expect(find.text('1 / 10'), findsOneWidget);
      attempt = (await repository.load()).exams.attempts.single;
      expect(attempt.done, isTrue);
      expect(attempt.blanks, 9);
      await tapExam(tester, 'Về danh sách bài luyện');
      await tapExam(tester, 'Tiến độ');
      expect(find.text('0 ngày liên tiếp'), findsOneWidget);
      expect(find.text('Chưa có dữ liệu tự đánh giá'), findsOneWidget);
      await tapExam(tester, 'Bài đọc');
      expect(find.text('Bài đọc · 1/10 câu'), findsOneWidget);
    },
  );

  testWidgets(
    'timeout ignores an unsaved choice and replaces runner with frozen result',
    (tester) async {
      await launch(tester);
      await openInstructions(tester);
      await tapExam(tester, 'Bắt đầu luyện đọc');
      final attempt = (await repository.load()).exams.attempts.single;
      await tapExam(
        tester,
        attempt.questions[0].choices[attempt.questions[0].correct],
      );
      now = attempt.deadline;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Kết quả luyện đọc'), findsOneWidget);
      final result = (await repository.load()).exams.attempts.single;
      expect(result.timedOut, isTrue);
      expect(result.correctCount, 0);
      expect(result.answers, isEmpty);
    },
  );

  testWidgets(
    'HSK 6 listening plays the correct clip and reveals its transcript after submission',
    (tester) async {
      final player = _PreviewPlayer();
      await launch(tester, player: player);
      final assets = tester.binding.defaultBinaryMessenger;
      final wav = pcmToWav(Uint8List(3200));
      final audio = [
        for (var i = 0; i < 10; i++)
          'assets/dev_exam_audio/draft-6-listening-$i.wav',
      ];
      String? clip;
      assets.setMockMessageHandler('flutter/assets', (data) async {
        final path = String.fromCharCodes(
          data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        if (path == 'AssetManifest.bin') {
          return const StandardMessageCodec().encodeMessage({
            for (final name in audio)
              name: [
                {'asset': name},
              ],
          });
        }
        if (audio.contains(path)) {
          clip = path;
          return ByteData.sublistView(wav);
        }
        return null;
      });
      addTearDown(() => assets.setMockMessageHandler('flutter/assets', null));
      await tapExam(tester, 'Luyện tập');
      await tapExam(tester, 'Thi thử');
      await tapExam(tester, 'Luyện 10 câu nghe · cấp 6');
      await tapExam(tester, 'Bắt đầu luyện nghe');
      final attempt = (await repository.load()).exams.attempts.single;
      final question = attempt.questions.first;
      expect(attempt.targetLevel, 6);
      expect(find.text('Luyện nghe · câu 1/10'), findsOneWidget);
      expect(find.textContaining(question.transcript!), findsNothing);
      await tapExam(tester, 'Nghe câu hỏi');
      expect(clip, audio.first);
      expect(player.playCount, 1);
      await tapExam(tester, question.choices[question.correct]);
      await tapExam(tester, 'Lưu đáp án');
      await tapExam(tester, 'Nộp bài luyện nghe');
      await tapExam(tester, 'Xác nhận nộp');
      expect(find.text('Kết quả luyện nghe'), findsOneWidget);
      expect(find.textContaining(question.transcript!), findsOneWidget);
      expect((await repository.load()).exams.attempts.single.correctCount, 1);
    },
  );

  if (const bool.fromEnvironment('HANYU_DEV_EXAMS')) {
    for (final width in [360.0, 390.0]) {
      testWidgets(
        'Dev full HSK 6 at $width px plays audio and scores both sections',
        (tester) async {
          final player = _PreviewPlayer();
          await launch(tester, player: player, width: width);
          final assets = tester.binding.defaultBinaryMessenger;
          final wav = pcmToWav(Uint8List(3200));
          final audio = [
            for (var i = 0; i < 10; i++)
              'assets/dev_exam_audio/draft-6-listening-$i.wav',
          ];
          String? clip;
          assets.setMockMessageHandler('flutter/assets', (data) async {
            final path = String.fromCharCodes(
              data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
            if (path == 'AssetManifest.bin') {
              return const StandardMessageCodec().encodeMessage({
                for (final name in audio)
                  name: [
                    {'asset': name},
                  ],
              });
            }
            if (audio.contains(path)) {
              clip = path;
              return ByteData.sublistView(wav);
            }
            return null;
          });
          addTearDown(
            () => assets.setMockMessageHandler('flutter/assets', null),
          );
          await tapExam(tester, 'Luyện tập');
          await tapExam(tester, 'Thi thử');
          await tapExam(tester, 'Mô phỏng 20 câu · HSK 6');
          await tapExam(tester, 'Bắt đầu mô phỏng');
          final attempt = (await repository.load()).exams.attempts.single;
          final question = attempt.questions.first;
          expect(attempt.targetLevel, 6);
          expect(find.text('Thi thử · câu 1/20'), findsOneWidget);
          expect(find.textContaining(question.transcript!), findsNothing);
          await tapExam(tester, 'Nghe câu hỏi');
          expect(clip, audio.first);
          expect(player.playCount, 1);
          await tapExam(tester, question.choices[question.correct]);
          await tapExam(tester, 'Lưu đáp án');
          await tapExam(tester, '11');
          final reading = attempt.questions[10];
          expect(find.text('Thi thử · câu 11/20'), findsOneWidget);
          expect(find.text('Nghe câu hỏi'), findsNothing);
          await tapExam(tester, reading.choices[reading.correct]);
          await tapExam(tester, 'Lưu đáp án');
          await tapExam(tester, 'Nộp bài thi');
          await tapExam(tester, 'Xác nhận nộp');
          expect(find.text('Kết quả thi thử'), findsOneWidget);
          expect(find.textContaining(question.transcript!), findsOneWidget);
          expect(find.text('Nghe 1/10 · Đọc 1/10'), findsOneWidget);
          expect(
            (await repository.load()).exams.attempts.single.correctCount,
            2,
          );
        },
      );
    }
  }

  testWidgets(
    'preview plays audio without showing answers or starting an exam',
    (tester) async {
      final player = _PreviewPlayer();
      await launch(tester, player: player);
      await tapExam(tester, 'Luyện tập');
      await tapExam(tester, 'Thi thử');
      await tapExam(tester, 'Bộ nháp định hướng cấp 1');
      final assets = tester.binding.defaultBinaryMessenger;
      final wav = pcmToWav(Uint8List(3200));
      const recognizedAsset = 'assets/dev_exam_audio/draft-1-listening-0.wav';
      String? asset;
      assets.setMockMessageHandler('flutter/assets', (data) async {
        asset = String.fromCharCodes(
          data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        return asset == recognizedAsset ? ByteData.sublistView(wav) : null;
      });
      addTearDown(() => assets.setMockMessageHandler('flutter/assets', null));
      expect(find.textContaining('Bản chữ dự thảo:'), findsNothing);
      await tapExam(tester, 'Nghe câu 1');
      expect(asset, recognizedAsset);
      expect(player.bytes, wav);
      expect(player.playCount, 1);
      expect(find.textContaining('Đáp án dự thảo:'), findsNothing);
      await tapExam(tester, 'Dừng audio');
      await tapExam(tester, 'Câu 1 · Nghe');
      expect(find.textContaining('Bản chữ dự thảo:'), findsOneWidget);
      expect((await repository.load()).exams.attempts, isEmpty);
      expect(find.text('Kết quả luyện đọc'), findsNothing);
    },
  );
}
