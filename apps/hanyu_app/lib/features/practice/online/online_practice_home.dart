import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_learner_menu.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/figma_icon.dart';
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
              FigmaIcon(
                FigmaGlyph.navPractice,
                color: context.hanyu.interactive,
              ),
              'Viết chữ',
              'Luyện thứ tự nét hoặc viết tay để tra chữ',
              OnlineWriting(api: api, soundEnabled: soundEnabled),
            ),
            (
              FigmaIcon(
                FigmaGlyph.cameraOutline,
                color: context.hanyu.interactive,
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
              const FigmaIcon(FigmaGlyph.conversation, size: 22),
              'Hội thoại',
              'Luyện nói theo tình huống',
              OnlineRoleplay(
                api: api,
                level: level,
                soundEnabled: soundEnabled,
              ),
            ),
            (
              const FigmaIcon(FigmaGlyph.exam, size: 22),
              'Thi thử',
              'Làm bài thi thử HSK',
              OnlineExams(api: api, soundEnabled: soundEnabled),
            ),
          ],
        ),
      ),
      if (userId case final String owner) ...[
        const SizedBox(height: 16),
        OnlineLearnerMenu(
          title: 'Công cụ học',
          items: [
            (
              const FigmaIcon(FigmaGlyph.library, size: 22),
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
