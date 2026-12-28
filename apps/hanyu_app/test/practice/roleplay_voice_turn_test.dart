import 'dart:convert';
import 'dart:typed_data';

import 'package:doanchuyennganh2/core/network/learner_api.dart';
import 'package:doanchuyennganh2/features/roleplay/online/online_roleplay.dart';
import 'package:doanchuyennganh2/core/media/practice_media.dart';
import 'package:doanchuyennganh2/core/media/speech_end_detector.dart';
import 'package:doanchuyennganh2/features/practice/domain/local_practice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Uint8List pcm(int frames, int level) {
  final samples = ByteData(frames * 320 * 2);
  for (var i = 0; i < samples.lengthInBytes; i += 2) {
    samples.setInt16(i, i % 4 == 0 ? level : -level, Endian.little);
  }
  return samples.buffer.asUint8List();
}

class _Recorder implements PracticeRecorder, SpeechAwareRecorder {
  bool ended = false, detection = false;
  @override
  set detectSpeechEnd(bool value) => detection = value;
  @override
  bool get speechEnded => ended && detection;
  @override
  bool get speechDetected => true;
  @override
  String? get interruption => null;
  @override
  Future<void> start() async {}
  @override
  Future<void> cancel() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<LocalMediaInput> stop() async => LocalMediaInput(
    id: 'recording',
    mime: 'audio/wav',
    bytes: pcmToWav(pcm(15, 2000)),
  );
}

void main() {
  test('silence and brief noise do not end a learner turn', () {
    final detector = SpeechEndDetector()
      ..add(pcm(100, 120))
      ..add(pcm(4, 2000))
      ..add(pcm(100, 0));
    expect(detector.hasSpeech, isFalse);
    expect(detector.ended, isFalse);
  });

  test('waits through a short pause and ends after sustained silence', () {
    final detector = SpeechEndDetector();
    final spoken = pcm(14, 2000);
    detector
      ..add(Uint8List.sublistView(spoken, 0, 101))
      ..add(Uint8List.sublistView(spoken, 101))
      ..add(pcm(55, 0));
    expect(detector.hasSpeech, isTrue);
    expect(detector.ended, isFalse);
    detector
      ..add(pcm(14, 2300))
      ..add(pcm(84, 0));
    expect(detector.ended, isFalse);
    detector.add(pcm(1, 0));
    expect(detector.ended, isTrue);
  });

  for (final example in [
    'automatically sends once',
    'shows the text before the voice',
    'edits the recognized text',
    'pauses sending when the app is hidden',
    'warns when replies are not configured',
    'offers text when transcription is not configured',
  ]) {
    final editBeforeSend = example == 'edits the recognized text';
    final hideBeforeSend = example == 'pauses sending when the app is hidden';
    final sound = example.startsWith('shows');
    final repliesConfigured = !example.startsWith('warns');
    final transcriptionConfigured = !example.startsWith('offers');
    testWidgets('voice turn $example', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final recorder = _Recorder();
      const root = '/v1/roleplay/sessions/demo';
      const opening = {
        'hanzi': '你好',
        'pinyin': 'nǐ hǎo',
        'vietnamese': 'Xin chào',
      };
      var hasDraft = false, hasTurn = false;
      var uploads = 0, sends = 0, voiceRequests = 0, canceled = 0;
      String? confirmedText;
      final client = MockClient((request) async {
        final path = request.url.path;
        final method = request.method;
        final body = switch ((method, path)) {
          ('GET', '/v1/roleplay/scenarios') => {
            'items': [
              {
                'id': 'directions',
                'title': 'Hỏi đường',
                'goal': 'Tìm đường đến trường',
              },
            ],
          },
          ('POST', '/v1/roleplay/sessions') => {'id': 'demo'},
          ('GET', root) => {
            'status': 'active',
            'version': 1,
            'completed_turns': hasTurn ? 1 : 0,
            'reply_configured': repliesConfigured,
            'transcription_configured': transcriptionConfigured,
            if (hasDraft && !hasTurn) 'pending_draft_id': 'draft',
            'scenario': {
              'title': 'Hỏi đường',
              'learner_role': 'Khách',
              'max_turns': 8,
              'opening': opening,
            },
            'turns': [
              if (hasTurn)
                {
                  'id': 'turn',
                  'transcript': confirmedText,
                  'reply_hanzi': '一直走。',
                  'reply_pinyin': 'Yìzhí zǒu.',
                  'reply_vietnamese': 'Đi thẳng.',
                  'text_version': 1,
                  'feedback': {
                    'summary_vi': 'Bạn hỏi đường rõ ràng.',
                    'issues': <Object>[],
                  },
                },
            ],
          },
          ('POST', '$root/transcription-jobs') => () {
            uploads++;
            return {'job_id': 'transcribe'};
          }(),
          ('GET', '/v1/jobs/transcribe') => () {
            hasDraft = true;
            return {
              'job_id': 'transcribe',
              'kind': 'transcription',
              'status': 'completed',
              'target': {'draft_id': 'draft'},
            };
          }(),
          ('GET', '$root/drafts/draft') => {
            'id': 'draft',
            'version': 1,
            'status': 'draft',
            'raw_transcript': '学校怎么走？',
          },
          ('POST', '$root/drafts/draft/confirm') => () {
            confirmedText = (jsonDecode(request.body) as Map)['text'] as String;
            return {
              'id': 'draft',
              'version': 2,
              'status': 'confirmed',
              'confirmed_text': confirmedText,
            };
          }(),
          ('POST', '$root/turn-jobs') => () {
            sends++;
            expect(
              (jsonDecode(request.body) as Map)['expected_draft_version'],
              2,
            );
            return {'job_id': 'reply'};
          }(),
          ('GET', '/v1/jobs/reply') => () {
            hasTurn = true;
            return {
              'job_id': 'reply',
              'kind': 'turn',
              'status': 'completed',
              'target': {'turn_id': 'turn'},
            };
          }(),
          ('POST', '$root/turns/turn/audio-jobs') => () {
            voiceRequests++;
            return {'job_id': 'voice', 'status': 'queued'};
          }(),
          ('GET', '/v1/jobs/voice') => {
            'job_id': 'voice',
            'kind': 'turn_audio',
            'status': 'processing',
          },
          ('POST', '/v1/jobs/voice/cancel') => () {
            canceled++;
            return {'job_id': 'voice', 'status': 'canceled'};
          }(),
          _ => fail('Unexpected request: $method $path'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      });
      addTearDown(client.close);
      final api = LearnerApi(
        origin: Uri.parse('https://api.example.test'),
        client: client,
        accessToken: () => 'test',
        refreshToken: (_) async => null,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            practiceRecorderFactoryProvider.overrideWithValue(() => recorder),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: OnlineRoleplay(api: api, level: 1, soundEnabled: sound),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final target = find.text(text).last;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pump();
      }

      await tap('Bắt đầu tình huống');
      await tester.pumpAndSettle();
      if (!repliesConfigured || !transcriptionConfigured) {
        expect(find.text('Bấm mic để nói'), findsNothing);
        expect(
          find.text('Nhập chữ'),
          repliesConfigured ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(
            repliesConfigured
                ? 'Mic hội thoại chưa sẵn sàng'
                : 'Hội thoại AI chưa sẵn sàng',
          ),
          findsOneWidget,
        );
        expect(uploads, 0);
        return;
      }
      if (!editBeforeSend && !hideBeforeSend) {
        await tap('Nhập chữ');
        await tester.enterText(find.byType(TextField), '我想去学校');
        expect(find.text('Bấm mic để nói'), findsNothing);
        await tap('Chuyển sang nói');
        await tester.pumpAndSettle();
        expect(find.text('Tiếp tục câu đang viết'), findsOneWidget);
      }
      await tap('Bấm mic để nói');
      recorder.ended = true;
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(uploads, 1);
      expect(sends, 0);
      if (editBeforeSend) {
        await tap('Sửa trước khi gửi');
        await tester.enterText(find.byType(TextField), '请问，学校怎么走？');
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        expect(sends, 0);
        await tap('Gửi để AI trả lời');
      } else if (hideBeforeSend) {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await tester.pump(const Duration(seconds: 4));
        expect(sends, 0);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tap('Gửi để AI trả lời');
      } else {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      await tester.pumpAndSettle();
      expect(voiceRequests, sound ? 1 : 0);
      expect(
        find.text('Đang tạo giọng đọc…'),
        sound ? findsOneWidget : findsNothing,
      );
      if (sound) {
        expect(find.text('Đi thẳng.').hitTestable(), findsOneWidget);
        await tap('Bấm mic để nói');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(uploads, 2, reason: 'A pending voice does not block speaking');
        expect(canceled, 1);
        expect(find.text('Đang tạo giọng đọc…'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
        return;
      }
      expect(confirmedText, editBeforeSend ? '请问，学校怎么走？' : '学校怎么走？');
      expect(sends, 1);
      expect(find.text('Đi thẳng.').hitTestable(), findsOneWidget);
      expect(find.text('Bạn hỏi đường rõ ràng.'), findsNothing);
      await tap('Góp ý câu vừa nói');
      await tester.pumpAndSettle();
      expect(find.text('Bạn hỏi đường rõ ràng.'), findsOneWidget);
      if (!editBeforeSend && !hideBeforeSend) {
        recorder.ended = false;
        await tap('Bấm mic để nói');
        expect(find.text('Đang nghe… Bạn có thể nói'), findsOneWidget);
        await tap('Hủy bản đang thu');
        await tester.pumpAndSettle();
        expect(uploads, 1);
        await tap('Tiếp tục câu đang viết');
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '我想去学校',
        );
      }
    });
  }
}
