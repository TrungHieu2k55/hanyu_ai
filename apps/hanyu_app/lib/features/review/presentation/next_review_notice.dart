import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';

String reviewDate(DateTime dueAt) {
  final local = dueAt.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return '$day/$month/${local.year}';
}

class NextReviewNotice extends StatelessWidget {
  const NextReviewNotice({required this.hanzi, required this.dueAt, super.key});
  final String hanzi;
  final DateTime dueAt;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: LearnerSurface(
        color: context.hanyu.soft,
        padding: const EdgeInsets.all(12),
        child: Text('Ôn tiếp $hanzi vào ${reviewDate(dueAt)}'),
      ),
    );
  }
}
