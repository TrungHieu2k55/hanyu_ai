import 'dart:async';

import 'package:doanchuyennganh2/core/media/mandarin_pronunciation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final speech = MandarinPronunciation.instance;
  for (final cancel in [false, true]) {
    test(
      'device voice respects its conversation owner (cancel=$cancel)',
      () async {
        final owner = Object();
        final ready = Completer<void>();
        final language = Completer<List<String>>();
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'getLanguages') {
            ready.complete();
            return language.future;
          }
          return 1;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final playback = speech.speak('请右转。', owner: owner);
        await ready.future.timeout(const Duration(seconds: 2));
        await speech.stopFor(cancel ? owner : Object());
        language.complete(['zh-CN']);
        expect(
          await playback,
          cancel ? PronunciationResult.unavailable : PronunciationResult.played,
        );
        expect(calls.contains('speak'), !cancel);
        expect(calls.contains('stop'), cancel);
      },
    );
  }
}
