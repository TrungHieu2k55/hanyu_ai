import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:doanchuyennganh2/app/local/local_providers.dart';
import 'package:doanchuyennganh2/core/local/local_models.dart';
import 'package:doanchuyennganh2/features/exam/domain/local_exam.dart';
import 'package:doanchuyennganh2/shared/widgets/async_commit_button.dart';
import 'package:doanchuyennganh2/shared/widgets/presentation_helpers.dart';

class LocalExamInstructions extends ConsumerWidget {
  const LocalExamInstructions({
    required this.pack,
    required this.data,
    this.mode = LocalExamMode.readingPractice,
    super.key,
  });
  final LocalExamPackage pack;
  final LocalSnapshot data;
  final LocalExamMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listening = mode == LocalExamMode.listeningPractice;
    final full = mode == LocalExamMode.fullExam;
    final available = switch (mode) {
      LocalExamMode.fullExam =>
        pack.readyForDevSimulation || pack.readyForFullExam,
      LocalExamMode.listeningPractice => pack.readyForListening,
      LocalExamMode.readingPractice => pack.readyForReading,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildPageTitle(
          '${mode.title} · cấp mục tiêu ${pack.targetLevel}',
          full
              ? '20 câu · 10 nghe và 10 đọc · 20 phút. Kết quả chỉ dùng để luyện tập.'
              : listening
              ? '10 câu nghe nháp · 20 phút. Bấm nghe ở mỗi câu. Bản chép và đáp án hiện sau khi nộp.'
              : '10 câu đọc nháp · 20 phút. Kết quả chỉ phản ánh bộ câu đang luyện, không phải điểm HSK được công nhận.',
        ),
        const SizedBox(height: 24),
        const Text(
          'Chọn rồi bấm Lưu đáp án. Chỉ đáp án đã lưu được chấm. Có thể rời bài và mở lại; đồng hồ vẫn chạy theo hạn nộp đã lưu.',
        ),
        const SizedBox(height: 16),
        const Text(
          'Hết giờ sẽ khóa và chấm đáp án đã lưu. Bản local dùng đồng hồ thiết bị, chưa có xác nhận thời gian từ máy chủ.',
        ),
        const SizedBox(height: 24),
        AsyncCommitButton(
          label: available
              ? (full
                    ? 'Bắt đầu mô phỏng'
                    : listening
                    ? 'Bắt đầu luyện nghe'
                    : 'Bắt đầu luyện đọc')
              : (listening ? 'Chưa đủ 10 câu nghe' : 'Chưa đủ 10 câu đọc'),
          enabled: available,
          intentKey: 'exam-start:${pack.id}:${data.revision}:${mode.name}',
          onCommit: (operationId) async {
            if (listening || full) {
              final installed = (await AssetManifest.loadFromAssetBundle(
                rootBundle,
              )).listAssets().toSet();
              if (pack.questions
                  .where(
                    (question) => question.section == ExamSection.listening,
                  )
                  .any(
                    (question) =>
                        !installed.contains(devExamAudioAsset(question)),
                  )) {
                throw const LocalDataException(
                  'Bản cài này thiếu tệp nghe dev. Hãy dùng bản build có audio.',
                );
              }
            }
            if (!context.mounted) return;
            await ref
                .read(localControllerProvider.notifier)
                .commit(
                  (r) => r.startExam(
                    pack.id,
                    mode,
                    revision: data.revision,
                    operationId: operationId,
                  ),
                );
            if (!context.mounted) return;
            final candidates = ref
                .read(localControllerProvider)
                .requireValue
                .exams
                .attempts
                .where((a) => a.packageId == pack.id && a.mode == mode)
                .toList();
            if (candidates.isNotEmpty) {
              context.go('/exams/attempts/${candidates.first.id}');
            }
          },
        ),
        const SizedBox(height: 16),
        const Text(
          'Nếu bộ này đang có bài làm dở, nút trên tiếp tục bài đó thay vì tạo trùng.',
        ),
      ],
    );
  }
}
