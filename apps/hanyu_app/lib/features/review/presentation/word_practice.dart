import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/hanzi_focus.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/widgets/status_panel.dart';

/// One card: the character in front, then reading, meaning and an example.
class WordFlashCard extends StatelessWidget {
  const WordFlashCard({
    required this.word,
    required this.revealed,
    required this.soundEnabled,
    super.key,
  });
  final Json word;
  final bool revealed, soundEnabled;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final hanzi = word['hanzi'] as String;
    return LearnerSurface(
      color: revealed ? colors.soft : colors.brandPanel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: HanziFocus(hanzi, dark: !revealed)),
          if (revealed) ...[
            const SizedBox(height: 12),
            if (word['pinyin'] case final String pinyin)
              Text(
                pinyin,
                textAlign: TextAlign.center,
                style: type.titleLarge?.copyWith(color: colors.interactive),
              ),
            const SizedBox(height: 4),
            Text(
              word['vietnamese'] as String? ?? 'Chưa có nghĩa Việt',
              textAlign: TextAlign.center,
              style: type.headlineSmall?.copyWith(
                color: colors.heading,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Center(
            child: PronunciationButton(
              hanzi: hanzi,
              soundEnabled: soundEnabled,
              showLabel: true,
              soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
            ),
          ),
          if (revealed)
            if (word['example'] case {
              'hanzi': final String example,
              'vietnamese': final String translation,
            }) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.border),
              const SizedBox(height: 12),
              Text(
                'Ví dụ',
                style: type.labelLarge?.copyWith(color: colors.muted),
              ),
              const SizedBox(height: 4),
              Text(example, style: type.titleMedium),
              Text(
                translation,
                style: type.bodyMedium?.copyWith(color: colors.muted),
              ),
            ],
        ],
      ),
    );
  }
}

/// Free practice with some words. It never moves the scheduled review dates.
class WordPractice extends StatefulWidget {
  const WordPractice({
    required this.words,
    required this.soundEnabled,
    this.onFinished,
    super.key,
  });
  final List<Json> words;
  final bool soundEnabled;

  /// Without it, the end of the round offers to start again.
  final VoidCallback? onFinished;

  @override
  State<WordPractice> createState() => _WordPracticeState();
}

class _WordPracticeState extends State<WordPractice> {
  late var queue = _shuffled();
  bool revealed = false;

  List<Json> _shuffled() => [...widget.words]..shuffle();

  void _answer(bool remembered) {
    setState(() {
      final card = queue.removeAt(0);
      if (!remembered) queue.add(card);
      revealed = false;
    });
    if (queue.isEmpty) widget.onFinished?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (queue.isEmpty) {
      return StatusPanel(
        highlighted: true,
        icon: Icons.task_alt,
        title: 'Đã nhớ hết ${widget.words.length} từ',
        message: 'Ôn lại lúc nào cũng được.',
        actionLabel: 'Ôn lại từ đầu',
        onAction: () => setState(() => queue = _shuffled()),
      );
    }
    final done = widget.words.length - queue.length;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Đã nhớ $done/${widget.words.length} từ',
          style: theme.titleMedium,
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: done / widget.words.length),
        const SizedBox(height: 16),
        WordFlashCard(
          word: queue.first,
          revealed: revealed,
          soundEnabled: widget.soundEnabled,
        ),
        const SizedBox(height: 12),
        if (!revealed)
          FilledButton(
            onPressed: () => setState(() => revealed = true),
            child: const Text('Lật thẻ'),
          )
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _answer(false),
                  child: const Text('Chưa nhớ'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => _answer(true),
                  child: const Text('Đã nhớ'),
                ),
              ),
            ],
          ),
        const SizedBox(height: 12),
        Text(
          'Từ chưa nhớ sẽ quay lại cuối lượt. Lượt này không đổi lịch ôn.',
          style: theme.bodyMedium?.copyWith(color: context.hanyu.muted),
        ),
      ],
    );
  }
}
