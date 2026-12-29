import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../practice/domain/local_practice.dart';
import '../../practice/presentation/local_audio_player.dart';
import '../../practice/presentation/recording_controls.dart';
import '../domain/path_models.dart';

/// Practice the whole word or its reviewed example with an explicit upload step.
class VocabularySpeechPractice extends StatefulWidget {
  const VocabularySpeechPractice({
    required this.word,
    required this.api,
    required this.soundEnabled,
    super.key,
  });

  final PathWord word;
  final LearnerApi api;
  final bool soundEnabled;

  @override
  State<VocabularySpeechPractice> createState() =>
      _VocabularySpeechPracticeState();
}

class _VocabularySpeechPracticeState extends State<VocabularySpeechPractice> {
  bool sentence = false, recording = false, sending = false, consent = false;
  LocalMediaInput? take;
  Json? result;

  String get reference => sentence ? widget.word.example : widget.word.hanzi;

  void changeTarget(bool practiceSentence) {
    setState(() {
      sentence = practiceSentence;
      take = null;
      result = null;
      consent = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final audio = take;
    final feedback = result;
    final busy = recording || sending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Luyện từ'),
              selected: !sentence,
              onSelected: busy ? null : (_) => changeTarget(false),
            ),
            ChoiceChip(
              label: const Text('Luyện câu'),
              selected: sentence,
              onSelected: busy || widget.word.example.isEmpty
                  ? null
                  : (_) => changeTarget(true),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LearnerSurface(
          child: Column(
            children: [
              Text(
                reference,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              if (!sentence) Text(widget.word.pinyin),
              Text(
                sentence ? widget.word.translation : widget.word.meaning,
                textAlign: TextAlign.center,
              ),
              PronunciationButton(
                hanzi: reference,
                label: 'Nghe mẫu',
                soundEnabled: widget.soundEnabled && !busy,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        RecordingControls(
          key: ValueKey(reference),
          enabled: !sending,
          maxRecordingSeconds: 19,
          recordedMessage: 'Bản thu tạm đã sẵn sàng. Nghe lại trước khi gửi.',
          onRecording: (value) => setState(() {
            recording = value;
            if (value) {
              take = null;
              result = null;
              consent = false;
            }
          }),
          onRecorded: (value) => setState(() {
            take = value;
            result = null;
          }),
        ),
        if (audio != null && !recording) ...[
          LocalAudioPlayer(
            input: audio,
            key: ValueKey(audio.id),
            enabled: !sending,
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: consent,
            title: const Text(
              'Đồng ý gửi bản thu tới dịch vụ nhận dạng giọng nói AI.',
            ),
            subtitle: const Text(
              'Bản thu được xử lý để chép lời. Bạn có thể nghe lại hoặc bỏ bản thu.',
            ),
            onChanged: sending
                ? null
                : (value) => setState(() => consent = value ?? false),
          ),
          OnlineAction(
            label: 'Đối chiếu bản thu',
            intent: '${audio.id}:$reference',
            enabled: consent && !sending,
            submit: (key) async {
              setState(() => sending = true);
              try {
                final reply = await widget.api.upload(
                  '/v1/study/vocabulary/${widget.word.id}/transcriptions',
                  key,
                  field: 'audio',
                  bytes: audio.bytes,
                  mime: audio.mime,
                  filename: 'speech.wav',
                  fields: {'reference': reference, 'consent': 'accepted'},
                );
                if (mounted) setState(() => result = reply);
              } finally {
                if (mounted) setState(() => sending = false);
              }
            },
          ),
          TextButton(
            onPressed: sending
                ? null
                : () => setState(() {
                    take = null;
                    result = null;
                    consent = false;
                  }),
            child: const Text('Bỏ bản thu'),
          ),
        ],
        if (feedback != null) ...[
          const SizedBox(height: 16),
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  feedback['matches'] == true
                      ? 'Bản chép lời khớp mẫu'
                      : 'Thử nghe và nói lại',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text('AI nghe được: ${feedback['transcript']}'),
                Text('Mẫu: ${feedback['reference']}'),
                const SizedBox(height: 8),
                const Text(
                  'Đây là đối chiếu nội dung bản chép lời. Hệ thống chưa có điểm thanh điệu hoặc phát âm chi tiết.',
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
