import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/practice_media.dart';
import '../../../core/local/local_models.dart';
import '../../../shared/widgets/status_panel.dart';
import '../domain/local_practice.dart';

class RecordingControls extends ConsumerStatefulWidget {
  const RecordingControls({
    required this.onRecording,
    required this.onRecorded,
    this.enabled = true,
    this.voiceTurn = false,
    this.maxRecordingSeconds = 60,
    this.recordedMessage =
        'Bản thu tạm đã sẵn sàng. Nghe lại rồi lưu bản nháp.',
    super.key,
  });
  final ValueChanged<bool> onRecording;
  final ValueChanged<LocalMediaInput> onRecorded;
  final bool enabled;
  final bool voiceTurn;
  final int maxRecordingSeconds;
  final String recordedMessage;
  @override
  ConsumerState<RecordingControls> createState() => _RecordingControlsState();
}

class _RecordingControlsState extends ConsumerState<RecordingControls>
    with WidgetsBindingObserver {
  late final PracticeRecorder recorder;
  Timer? timer;
  bool recording = false, working = false, leaveRequested = false;
  late final Stopwatch watch;
  String? message;
  bool permissionDenied = false;
  @override
  void initState() {
    super.initState();
    recorder = ref.read(practiceRecorderFactoryProvider)();
    watch = ref.read(practiceStopwatchFactoryProvider)();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.inactive && recording)) {
      leaveRequested = true;
      if (recording && !working) unawaited(stop());
    }
  }

  Future<void> start() async {
    if (working || recording) return;
    setState(() {
      working = true;
      message = null;
      permissionDenied = false;
      leaveRequested = false;
    });
    widget.onRecording(true);
    try {
      final speech = recorder;
      if (speech is SpeechAwareRecorder) {
        (speech as SpeechAwareRecorder).detectSpeechEnd = widget.voiceTurn;
      }
      await recorder.start();
      if (!mounted) {
        await recorder.cancel();
        return;
      }
      recording = true;
      watch.reset();
      watch.start();
      timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        final source = recorder;
        final speech = source is SpeechAwareRecorder
            ? source as SpeechAwareRecorder
            : null;
        if (leaveRequested || recorder.interruption != null) {
          unawaited(stop());
        } else if (widget.voiceTurn &&
            speech?.speechDetected == false &&
            watch.elapsedMilliseconds >= 12000) {
          unawaited(stop(discard: true, noSpeech: true));
        } else if (watch.elapsedMilliseconds >=
                widget.maxRecordingSeconds * 1000 ||
            speech?.speechEnded == true) {
          unawaited(stop());
        } else {
          setState(() {});
        }
      });
    } catch (e) {
      widget.onRecording(false);
      if (mounted) {
        setState(() {
          permissionDenied = e is MicrophonePermissionDenied;
          message = switch (e) {
            MicrophonePermissionDenied issue => issue.message,
            LocalDataException issue => issue.message,
            _ => 'Chưa ghi được. Kiểm tra quyền mic/thiết bị; vẫn có thể nhập văn bản.',
          };
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
    if (mounted && recording && leaveRequested) await stop();
  }

  Future<void> stop({bool discard = false, bool noSpeech = false}) async {
    if (working || !recording) return;
    setState(() => working = true);
    timer?.cancel();
    watch.stop();
    try {
      final input = await recorder.stop();
      if (mounted) {
        if (input != null &&
            !discard &&
            (!widget.voiceTurn ||
                (!leaveRequested && recorder.interruption == null))) {
          widget.onRecorded(input);
        }
        setState(
          () => message = noSpeech
              ? 'Chưa nghe thấy giọng nói. Bấm mic để thử lại.'
              : widget.voiceTurn && leaveRequested
              ? 'Đã dừng mic khi rời app. Bấm mic để nói tiếp.'
              : discard
              ? 'Đã hủy bản thu tạm.'
              : input == null
              ? 'Chưa có âm thanh thu được. Hãy thử lại hoặc nhập văn bản.'
              : recorder.interruption ?? widget.recordedMessage,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Bản thu bị gián đoạn. Chưa lưu audio; bản chữ vẫn còn.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          working = false;
          recording = false;
        });
        widget.onRecording(false);
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    watch.stop();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(recorder.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (recording && widget.voiceTurn)
        Semantics(
          liveRegion: true,
          child: const Text('Đang nghe… Bạn có thể nói'),
        ),
      if (recording)
        Text(
          '${(watch.elapsed.inSeconds ~/ 60).toString().padLeft(2, '0')}:${(watch.elapsed.inSeconds % 60).toString().padLeft(2, '0')} / 01:00',
        ),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          if (!recording && widget.voiceTurn)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: !widget.enabled || working ? null : start,
                icon: const Icon(Icons.mic_none),
                label: Text(working ? 'Đang mở microphone…' : 'Bấm mic để nói'),
              ),
            )
          else if (!recording)
            OutlinedButton.icon(
              onPressed: !widget.enabled || working ? null : start,
              icon: const Icon(Icons.mic_none),
              label: Text(working ? 'Đang mở microphone…' : 'Ghi âm / ghi lại'),
            ),
          if (recording)
            FilledButton(
              onPressed: working ? null : () => stop(),
              child: Text(widget.voiceTurn ? 'Gửi ngay' : 'Dừng ghi âm'),
            ),
          if (recording)
            TextButton(
              onPressed: working ? null : () => stop(discard: true),
              child: const Text('Hủy bản đang thu'),
            ),
        ],
      ),
      if (message != null)
        if (permissionDenied)
          StatusPanel(
            icon: Icons.mic_off_outlined,
            illustration: SvgPicture.asset(
              'assets/figma/permission-microphone.svg',
            ),
            title: 'Bạn vẫn có thể nhập chữ',
            message: message!,
          )
        else
          Semantics(liveRegion: true, child: Text(message!)),
      if (widget.voiceTurn) const SizedBox(height: 8),
      Text(
        widget.voiceTurn
            ? 'Chờ dòng “Đang nghe” rồi nói. Ngừng nói để tự gửi bản thu.'
            : 'Chỉ thu khi bạn bắt đầu. Chưa tự chuyển giọng nói thành chữ. Bản chưa lưu sẽ mất khi đóng trang.',
      ),
    ],
  );
}
