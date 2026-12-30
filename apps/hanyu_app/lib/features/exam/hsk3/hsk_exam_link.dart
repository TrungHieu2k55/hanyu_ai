import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../core/theme/app_theme.dart';
import 'exam_screen.dart';

class HskExamLink extends StatelessWidget {
  const HskExamLink({super.key, this.api});
  final LearnerApi? api;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: FilledButton(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.all(18),
        backgroundColor: AppTheme.jade,
        foregroundColor: Colors.white,
      ),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Theme(
            data: AppTheme.learner,
            child: ExamScreen(api: api),
          ),
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.school_outlined),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Thi thử HSK 3.0',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                ),
                SizedBox(height: 4),
                Text(
                  'Cấp 1–6 · Luyện nhanh hoặc thi mô phỏng',
                  style: TextStyle(fontSize: 14),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right),
        ],
      ),
    ),
  );
}
