import 'package:flutter/material.dart';

import '../../../shared/online/online_learner_menu.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../practice/domain/local_practice.dart';
import '../../practice/presentation/local_audio_player.dart';
import '../../practice/presentation/recording_controls.dart';
import '../data/sample_scenarios.dart';
import '../domain/scenario.dart';

class OnlineRoleplaySamples extends StatelessWidget {
  const OnlineRoleplaySamples({required this.soundEnabled, super.key});

  final bool soundEnabled;

  @override
  Widget build(BuildContext context) => OnlineLearnerMenu(
    title: 'Luyện theo mẫu',
    items: [
      for (final (index, scenario) in sampleScenarios.indexed)
        (
          const [
            ToneIcon(Icons.luggage_rounded, tone: HanyuTone.indigo),
            ToneIcon(Icons.directions_rounded),
            ToneIcon(Icons.shopping_bag_rounded, tone: HanyuTone.amber),
            ToneIcon(Icons.handshake_rounded, tone: HanyuTone.rose),
          ][index],
          scenario.title,
          scenario.goal,
          _SamplePractice(scenario: scenario, soundEnabled: soundEnabled),
        ),
    ],
  );
}

class _SamplePractice extends StatefulWidget {
  const _SamplePractice({required this.scenario, required this.soundEnabled});

  final Scenario scenario;
  final bool soundEnabled;

  @override
  State<_SamplePractice> createState() => _SamplePracticeState();
}

class _SamplePracticeState extends State<_SamplePractice> {
  bool showSample = false;
  bool recording = false;
  LocalMediaInput? recordingInput;

  @override
  Widget build(BuildContext context) {
    final scenario = widget.scenario;
    final palette = context.hanyu;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerSurface(
          color: palette.soft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Luyện nói theo mẫu', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(scenario.goal),
              const SizedBox(height: 8),
              Text('Bạn: ${scenario.role}'),
              Text('Bạn tập cùng: ${scenario.partner}'),
              const SizedBox(height: 8),
              Text(
                'Bài mẫu soạn sẵn. Bản thu chỉ dùng để nghe lại trên màn này.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SampleLine(
          title: 'Câu mở đầu',
          lines: scenario.opening,
          soundEnabled: widget.soundEnabled,
          enabled: !recording,
        ),
        const SizedBox(height: 16),
        Text('Đến lượt bạn', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        RecordingControls(
          onRecording: (value) {
            if (mounted) setState(() => recording = value);
          },
          onRecorded: (input) => setState(() => recordingInput = input),
          recordedMessage: 'Bản thu đã sẵn sàng để nghe lại.',
        ),
        if (recordingInput case final LocalMediaInput input)
          LocalAudioPlayer(
            input: input,
            key: ValueKey(input.id),
            enabled: !recording,
          ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => setState(() => showSample = !showSample),
          child: Text(showSample ? 'Ẩn lời thoại mẫu' : 'Xem lời thoại mẫu'),
        ),
        if (showSample) ...[
          const SizedBox(height: 12),
          _SampleLine(
            title: 'Gợi ý câu trả lời',
            lines: [scenario.suggestion],
            soundEnabled: widget.soundEnabled,
            enabled: !recording,
          ),
          const SizedBox(height: 8),
          _SampleLine(
            title: 'Câu tiếp theo của bạn tập cùng',
            lines: scenario.reply,
            soundEnabled: widget.soundEnabled,
            enabled: !recording,
          ),
        ],
      ],
    );
  }
}

class _SampleLine extends StatelessWidget {
  const _SampleLine({
    required this.title,
    required this.lines,
    required this.soundEnabled,
    required this.enabled,
  });

  final String title;
  final List<String> lines;
  final bool soundEnabled, enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(lines.first, style: theme.textTheme.titleLarge),
          for (final line in lines.skip(1)) Text(line),
          const SizedBox(height: 8),
          if (enabled)
            Align(
              alignment: Alignment.centerLeft,
              child: PronunciationButton(
                hanzi: lines.first,
                soundEnabled: soundEnabled,
                showLabel: true,
              ),
            ),
        ],
      ),
    );
  }
}
