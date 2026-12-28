import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_learner_menu.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../exam/online/online_exams.dart';
import '../../extended_learning/online/online_study.dart';
import '../../ocr/online/online_ocr.dart';
import '../../roleplay/online/online_roleplay.dart';
import '../../writing/online/online_writing.dart';

class OnlinePracticeHome extends StatelessWidget {
  const OnlinePracticeHome({
    super.key,
    required this.api,
    required this.level,
    required this.soundEnabled,
    this.userId,
  });

  final LearnerApi api;
  final int level;
  final bool soundEnabled;
  final String? userId;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LearnerSplit(
        main: OnlineLearnerMenu(
          title: 'Viết và tra chữ',
          items: [
            (
              const ToneIcon(Icons.draw_rounded),
              'Viết chữ',
              'Luyện thứ tự nét hoặc viết tay để tra chữ',
              OnlineWriting(api: api, soundEnabled: soundEnabled),
            ),
            (
              const ToneIcon(
                Icons.photo_camera_rounded,
                tone: HanyuTone.indigo,
              ),
              onlinePhotoWritingTitle,
              'Tra chữ Hán từ ảnh',
              OnlineOcr(api: api, soundEnabled: soundEnabled),
            ),
          ],
        ),
        aside: OnlineLearnerMenu(
          title: 'Hội thoại và thi thử',
          items: [
            (
              const ToneIcon(Icons.forum_rounded, tone: HanyuTone.rose),
              'Hội thoại',
              'Luyện nói theo tình huống',
              OnlineRoleplay(
                api: api,
                level: level,
                soundEnabled: soundEnabled,
              ),
            ),
            (
              const ToneIcon(Icons.assignment_rounded, tone: HanyuTone.amber),
              'Thi thử',
              'Làm bài thi thử HSK',
              OnlineExams(api: api, soundEnabled: soundEnabled),
            ),
          ],
        ),
      ),
      if (userId case final String owner) ...[
        const SizedBox(height: 20),
        OnlineLearnerMenu(
          title: 'Công cụ học',
          items: [
            (
              const ToneIcon(Icons.menu_book_rounded, tone: HanyuTone.green),
              'Bài học và công cụ',
              'Mở bài học, bộ từ và sổ lỗi',
              OnlineStudy(api: api, userId: owner, soundEnabled: soundEnabled),
            ),
          ],
        ),
      ],
    ],
  );
}
