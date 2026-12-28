import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import 'lesson_word_practice.dart';
import '../domain/path_models.dart';

class LessonWordPreview extends StatelessWidget {
  const LessonWordPreview({
    required this.words,
    required this.soundEnabled,
    super.key,
  });

  final List<PathWord> words;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) {
    final featured = words.take(2).toList(growable: false);
    if (featured.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Từ trong bài'),
          const SizedBox(height: 10),
          LearnerSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (final (index, word) in featured.indexed) ...[
                  if (index > 0) Divider(height: 1, color: colors.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                word.hanzi,
                                style: theme.headlineSmall?.copyWith(
                                  fontFamily: 'Noto Sans SC',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    word.pinyin,
                                    style: theme.titleSmall?.copyWith(
                                      color: colors.interactive,
                                    ),
                                  ),
                                  Text(
                                    word.meaning,
                                    style: theme.bodyMedium?.copyWith(
                                      color: colors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        PronunciationButton(
                          key: ValueKey(word.id),
                          hanzi: word.hanzi,
                          label: 'Nghe phát âm ${word.hanzi}',
                          soundEnabled: soundEnabled,
                        ),
                      ],
                    ),
                  ),
                ],
                Divider(height: 1, color: colors.border),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: LessonWordPracticeButton(
                    words: words,
                    soundEnabled: soundEnabled,
                    inline: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
