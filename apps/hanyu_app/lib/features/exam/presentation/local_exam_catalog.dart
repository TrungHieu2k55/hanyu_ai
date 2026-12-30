import '../hsk3/hsk_exam_link.dart';
import '../../support/presentation/report_content_button.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:doanchuyennganh2/core/local/local_models.dart';

import '../../../core/media/practice_media.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../content/application/learning_catalog.dart';

import 'package:doanchuyennganh2/features/exam/domain/local_exam.dart';
import 'package:doanchuyennganh2/shared/widgets/presentation_helpers.dart';

class LocalExamCatalog extends StatelessWidget {
  const LocalExamCatalog({required this.data, super.key});
  final LocalSnapshot data;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const HskExamLink(),
      buildPageTitle(
        'Thi thử và luyện đọc',
        data.catalog.active != null
            ? 'Câu hỏi từ gói đang dùng. Thi đầy đủ cần audio.'
            : 'Sáu bộ đề dev, mỗi bộ 10 câu nghe và 10 câu đọc. Audio tổng hợp và độ khó còn chờ duyệt.',
      ),
      const SizedBox(height: 24),
      for (final attempt in data.exams.attempts.where((a) => !a.done))
        buildActionTile(
          Icons.play_circle_outline,
          'Tiếp tục ${attempt.mode.activityLabel.toLowerCase()} · cấp ${attempt.targetLevel}',
          '${attempt.answers.length}/${attempt.questions.length} đáp án đã lưu · đồng hồ vẫn chạy',
          () => context.push('/exams/attempts/${attempt.id}'),
        ),
      if (catalogExams(data.catalog).isEmpty)
        const Text('Gói đang dùng chưa có câu hỏi.'),
      for (final pack in catalogExams(data.catalog)) ...[
        buildActionTile(
          Icons.quiz_outlined,
          'Bộ nháp định hướng cấp ${pack.targetLevel}',
          pack.fromCatalog
              ? '${pack.questions.length} câu · thiếu audio cho phần nghe'
              : pack.readyForDevSimulation
              ? '20 câu dự thảo · có mô phỏng trong bản dev'
              : '20 câu dự thảo · xem trước audio dev',
          () => context.push('/exams/packages/${pack.id}'),
        ),
        if (pack.readyForDevSimulation)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton(
              onPressed: () => context.push(
                '/exams/packages/${pack.id}/instructions?mode=full',
              ),
              child: Text('Mô phỏng 20 câu · HSK ${pack.targetLevel}'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: OutlinedButton(
            onPressed: !pack.readyForReading
                ? null
                : () => context.push('/exams/packages/${pack.id}/instructions'),
            child: Text(
              pack.readyForReading
                  ? 'Luyện 10 câu đọc · cấp ${pack.targetLevel}'
                  : 'Chưa đủ 10 câu đọc',
            ),
          ),
        ),
        if (pack.readyForListening)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: OutlinedButton.icon(
              onPressed: () => context.push(
                '/exams/packages/${pack.id}/instructions?mode=listening',
              ),
              icon: const Icon(Icons.headphones_outlined),
              label: Text('Luyện 10 câu nghe · cấp ${pack.targetLevel}'),
            ),
          ),
      ],
      const SizedBox(height: 24),
      buildSectionHeading('Lịch sử bài đã nộp'),
      if (data.exams.attempts.every((a) => !a.done))
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('Chưa có bài đã nộp.'),
        ),
      for (final attempt in data.exams.attempts.where((a) => a.done))
        buildActionTile(
          Icons.task_alt,
          '${attempt.mode.title} · ${attempt.correctCount}/${attempt.questions.length} câu',
          'Cấp mục tiêu ${attempt.targetLevel} · ${attempt.timedOut ? 'hết giờ' : 'đã nộp'} · ${attempt.blanks} câu bỏ trống',
          () => context.push('/exams/attempts/${attempt.id}'),
        ),
    ],
  );
}

class LocalExamPackagePreview extends ConsumerStatefulWidget {
  const LocalExamPackagePreview({required this.pack, super.key});
  final LocalExamPackage pack;
  @override
  ConsumerState<LocalExamPackagePreview> createState() =>
      _LocalExamPreviewState();
}

class _LocalExamPreviewState extends ConsumerState<LocalExamPackagePreview> {
  late final PracticePlayer player = ref.read(practicePlayerFactoryProvider)();
  StreamSubscription<bool>? playback;
  PracticePlayer? usedPlayer;
  String? playing, unavailable;
  bool loading = false;

  LocalExamPackage get pack => widget.pack;

  @override
  void dispose() {
    final active = usedPlayer;
    if (active != null) {
      unawaited(playback?.cancel());
      unawaited(active.dispose().catchError((Object _) {}));
    }
    super.dispose();
  }

  Future<void> play(LocalExamQuestion question) async {
    if (loading) return;
    final stop = playing == question.id;
    setState(() {
      loading = true;
      unavailable = null;
    });
    try {
      final active = usedPlayer ??= player;
      playback ??= active.playing.listen(
        (audible) {
          if (!audible && !loading && mounted) setState(() => playing = null);
        },
        onError: (Object _) {
          if (mounted) {
            setState(() {
              unavailable = playing;
              playing = null;
            });
          }
        },
      );
      await active.pause();
      if (!mounted) return;
      if (stop) {
        setState(() => playing = null);
        return;
      }
      final data = await rootBundle.load(devExamAudioAsset(question));
      if (!mounted) return;
      await active.load(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      if (!mounted) return;
      setState(() => playing = question.id);
      await active.play();
    } catch (_) {
      if (mounted) {
        setState(() {
          unavailable = question.id;
          playing = null;
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      buildPageTitle(
        'Đề dự thảo · cấp ${pack.targetLevel}',
        pack.fromCatalog
            ? 'Câu hỏi từ gói học liệu đang dùng. Xem trước không tạo bài làm.'
            : 'Nội dung do trợ lý soạn, chưa được người biết tiếng Trung kiểm duyệt. Xem nháp không tạo bài làm hoặc điểm.',
      ),
      const SizedBox(height: 20),
      OutlinedButton(
        onPressed: !pack.readyForReading
            ? null
            : () => context.push('/exams/packages/${pack.id}/instructions'),
        child: const Text('Luyện riêng phần đọc'),
      ),
      const SizedBox(height: 20),
      Text(
        pack.fromCatalog
            ? 'Mở chi tiết để xem bản chữ và đáp án phục vụ kiểm duyệt.'
            : 'Nghe audio tổng hợp dev trước, rồi mở câu để đối chiếu bản chữ và đáp án. Giọng đọc còn chờ duyệt.',
      ),
      const SizedBox(height: 16),
      for (var i = 0; i < pack.questions.length; i++) ...[
        if (!pack.fromCatalog &&
            pack.questions[i].section == ExamSection.listening)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: loading ? null : () => play(pack.questions[i]),
              icon: Icon(
                playing == pack.questions[i].id
                    ? Icons.stop_circle_outlined
                    : Icons.volume_up_outlined,
              ),
              label: Text(
                playing == pack.questions[i].id
                    ? 'Dừng audio'
                    : 'Nghe câu ${i + 1}',
              ),
            ),
          ),
        if (pack.questions[i].transcript case final String transcript
            when unavailable == pack.questions[i].id)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Không phát được tệp dev. Có thể dùng giọng trên thiết bị.',
              ),
              PronunciationButton(hanzi: transcript, soundEnabled: true),
            ],
          ),
        ExpansionTile(
          key: ValueKey(pack.questions[i].id),
          title: Text(
            'Câu ${i + 1} · ${pack.questions[i].section == ExamSection.listening ? 'Nghe' : 'Đọc'}',
          ),
          subtitle: Text(pack.questions[i].prompt),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pack.questions[i].transcript != null) ...[
                    Text('Bản chữ dự thảo: ${pack.questions[i].transcript}'),
                    const SizedBox(height: 12),
                  ],
                  ReportContentButton(
                    contentId: pack.questions[i].id,
                    version: pack.version,
                    label: 'Đề nháp · câu ${i + 1}',
                    route: '/exams/packages/${pack.id}',
                  ),
                  for (final choice in pack.questions[i].choices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('• $choice'),
                    ),
                  Text(
                    'Đáp án dự thảo: ${pack.questions[i].choices[pack.questions[i].correct]}',
                  ),
                  const SizedBox(height: 8),
                  if (pack.questions[i].section == ExamSection.reading)
                    Text(pack.questions[i].explanation),
                ],
              ),
            ),
          ],
        ),
      ],
    ],
  );
}
