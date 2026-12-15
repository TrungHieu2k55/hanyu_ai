import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/figma_icon.dart';

class LearnReviewCard extends StatelessWidget {
  const LearnReviewCard({
    required this.onPressed,
    this.dueCount,
    this.sessionProgress,
    super.key,
  });

  final VoidCallback onPressed;
  final int? dueCount;
  final String? sessionProgress;

  @override
  Widget build(BuildContext context) {
    final title = sessionProgress != null
        ? 'Tiếp tục ôn từ'
        : dueCount != null && dueCount! > 0
        ? 'Ôn $dueCount từ đến hạn'
        : 'Ôn từ của bạn';
    final detail =
        sessionProgress ??
        (dueCount == 0
            ? 'Hôm nay chưa có thẻ đến hạn.'
            : 'Lịch ôn tự điều chỉnh sau mỗi lượt đánh giá.');
    return Material(
      color: dueCount == 0 && sessionProgress == null
          ? context.hanyu.soft
          : context.hanyu.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              FigmaIcon(
                FigmaGlyph.navReview,
                size: 24,
                color: context.hanyu.interactive,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(detail, style: TextStyle(color: context.hanyu.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: context.hanyu.interactive),
            ],
          ),
        ),
      ),
    );
  }
}
