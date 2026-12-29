import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';

/// The end of a conversation: how much was said and what to say better.
class ConversationSummary extends StatelessWidget {
  const ConversationSummary({
    required this.turns,
    required this.soundEnabled,
    super.key,
  });
  final List<Json> turns;
  final bool soundEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final seen = <String>{};
    final corrections = [
      for (final turn in turns)
        if (turn['feedback'] case final Json feedback)
          for (final issue in jsonRows(feedback, 'issues'))
            if (seen.add('${issue['original']}→${issue['suggestion']}')) issue,
    ];
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Tổng kết hội thoại'),
          const SizedBox(height: 4),
          Text(
            turns.isEmpty
                ? 'Phiên đã kết thúc, bạn chưa nói câu nào.'
                : corrections.isEmpty
                ? 'Bạn đã nói ${turns.length} câu, không có chỗ nào cần sửa.'
                : 'Bạn đã nói ${turns.length} câu, '
                      '${corrections.length} chỗ nên nói lại:',
          ),
          for (final issue in corrections) ...[
            const Divider(height: 28),
            Text(
              issue['original'] as String,
              style: type.bodyLarge?.copyWith(color: colors.muted),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    issue['suggestion'] as String,
                    style: type.titleLarge,
                  ),
                ),
                PronunciationButton(
                  hanzi: issue['suggestion'] as String,
                  soundEnabled: soundEnabled,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(issue['explanation_vi'] as String),
          ],
        ],
      ),
    );
  }
}
