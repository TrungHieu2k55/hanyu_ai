import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import 'next_review_notice.dart';

/// The end of a review: what was remembered and when to come back.
class ReviewSummary extends StatelessWidget {
  const ReviewSummary({required this.session, required this.onDone, super.key});
  final Json session;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final reviewed = jsonRows(
      session,
      'cards',
    ).where((card) => card['state'] == 'reviewed').toList();
    final forgotten = [
      for (final card in reviewed)
        if (card['quality'] == 0) card['hanzi'] as String,
    ];
    // Servers from before this summary do not send the ratings.
    final rated =
        reviewed.isNotEmpty && reviewed.every((card) => card['quality'] is int);
    final dates = [
      for (final card in reviewed)
        if (card['next_due_at'] case final String raw) ?DateTime.tryParse(raw),
    ]..sort();
    final skipped = session['skipped_count'] as int;
    Widget row(IconData icon, Color color, String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ],
      ),
    );
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Xong phiên ôn'),
          const SizedBox(height: 4),
          Text('Đã ôn ${session['reviewed_count']}/${session['total']} thẻ'),
          if (rated) ...[
            row(
              Icons.check_circle_outline,
              colors.success,
              'Nhớ ${reviewed.length - forgotten.length} từ',
            ),
            row(
              Icons.replay_rounded,
              colors.warm,
              forgotten.isEmpty
                  ? 'Quên 0 từ'
                  : 'Quên ${forgotten.length} từ: ${forgotten.join(', ')}',
            ),
          ],
          if (skipped > 0)
            row(
              Icons.skip_next_outlined,
              colors.muted,
              '$skipped thẻ đã bỏ qua',
            ),
          if (dates.firstOrNull case final next?)
            row(
              Icons.event_outlined,
              colors.interactive,
              'Lần ôn tới: ${reviewDate(next)}',
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onDone, child: const Text('Về lịch ôn')),
        ],
      ),
    );
  }
}
