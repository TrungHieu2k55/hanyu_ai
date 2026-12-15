import 'package:flutter/material.dart';

import '../../../shared/online/learning_illustration.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/status_panel.dart';
import '../presentation/question_choices.dart';

Future<void> openExamMistakePractice(
  BuildContext context, {
  required LearnerApi api,
  required String attemptId,
}) {
  final path = '/v1/test-attempts/$attemptId';
  return openOnlinePage(
    context,
    'Luyện lại câu sai',
    OnlineResource(() async {
      final responses = await Future.wait([
        api.get('$path/result'),
        api.get(path),
      ]);
      final questionDetails = {
        for (final question in jsonRows(responses[1], 'questions'))
          question['id']: question,
      };
      return {
        'items': [
          for (final answer in jsonRows(responses[0], 'answers'))
            if (isSavedExamMistake(answer))
              {...?questionDetails[answer['question_id']], ...answer},
        ],
      };
    }, (data, _) => _ExamMistakePractice(api: api, questions: jsonRows(data))),
  );
}

bool isSavedExamMistake(Json answer) =>
    answer['selected_index'] is int && answer['is_correct'] == false;

class ExamMistakeEntries extends StatelessWidget {
  const ExamMistakeEntries({
    super.key,
    required this.api,
    required this.entries,
  });

  final LearnerApi api;
  final List<Json> entries;

  @override
  Widget build(BuildContext context) {
    final attempts = <String, Json>{};
    for (final entry in entries) {
      if (entry['source'] != 'exam') continue;
      if (entry['event_id'] case final String id) {
        attempts.putIfAbsent(id, () => entry);
      }
    }
    final theme = Theme.of(context);
    final palette = context.hanyu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Câu sai trong đề thi', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (attempts.isEmpty) const Text('Chưa có câu thi làm sai.'),
        for (final MapEntry(key: id, value: entry) in attempts.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                minTileHeight: 64,
                leading: Icon(Icons.quiz_outlined, color: palette.interactive),
                title: const Text('Luyện lại câu sai'),
                subtitle: Text(_date(context, entry['happened_at'] as String)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    openExamMistakePractice(context, api: api, attemptId: id),
              ),
            ),
          ),
      ],
    );
  }

  String _date(BuildContext context, String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return 'Bài thi đã nộp';
    final material = MaterialLocalizations.of(context);
    return '${material.formatCompactDate(date)}'
        ' · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: true)}';
  }
}

class _ExamMistakePractice extends StatefulWidget {
  const _ExamMistakePractice({required this.api, required this.questions});

  final LearnerApi api;
  final List<Json> questions;

  @override
  State<_ExamMistakePractice> createState() => _ExamMistakePracticeState();
}

class _ExamMistakePracticeState extends State<_ExamMistakePractice> {
  final questionStart = GlobalKey();
  int index = 0;
  int? selected;
  int correctCount = 0;
  bool checked = false;

  @override
  Widget build(BuildContext context) {
    final questions = widget.questions;
    if (questions.isEmpty) {
      return const StatusPanel(
        icon: Icons.check_circle_outline,
        title: 'Không có câu sai để luyện',
        message: 'Bài thi này không có câu đã chọn đáp án sai.',
      );
    }
    if (index == questions.length) {
      return StatusPanel(
        highlighted: true,
        icon: Icons.task_alt,
        title: 'Đã luyện xong',
        message:
            'Bạn trả lời đúng $correctCount / ${questions.length} câu trong lượt luyện này.',
        actionLabel: 'Luyện lại từ đầu',
        onAction: () {
          setState(() {
            index = 0;
            correctCount = 0;
          });
        },
      );
    }

    final question = questions[index];
    final options = (question['options'] as List).cast<String>();
    final correct = question['correct_index'] as int;
    final theme = Theme.of(context);
    final palette = context.hanyu;
    return Column(
      key: questionStart,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Câu ${index + 1} / ${questions.length}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: (index + 1) / questions.length),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            question['prompt'] as String,
            style: theme.textTheme.titleLarge,
          ),
        ),
        if (question['illustration'] case final Json image) ...[
          const SizedBox(height: 12),
          LearningIllustration(api: widget.api, image: image, zoom: true),
        ],
        if (question['audio_media_id'] case final String audio) ...[
          const SizedBox(height: 12),
          OnlineAudio(
            key: ValueKey(question['question_id']),
            label: 'Nghe đoạn ghi âm',
            secondary: true,
            load: (_) => signedAudio(widget.api, audio),
          ),
        ],
        const SizedBox(height: 16),
        QuestionChoices(
          choices: options,
          selected: selected,
          enabled: !checked,
          onSelected: (choice) => setState(() => selected = choice),
        ),
        if (checked)
          StatusPanel(
            icon: selected == correct
                ? Icons.check_circle_outline
                : Icons.info_outline,
            title: selected == correct ? 'Chính xác' : 'Chưa đúng',
            message: [
              'Đáp án đúng: ${options[correct]}',
              if (question['explanation'] case final String explanation)
                explanation,
            ].join('\n'),
          ),
        if (checked) const SizedBox(height: 12),
        FilledButton(
          onPressed: checked
              ? _next
              : selected != null
              ? () {
                  setState(() {
                    checked = true;
                    if (selected == correct) correctCount++;
                  });
                }
              : null,
          child: Text(
            !checked
                ? 'Kiểm tra đáp án'
                : index + 1 == questions.length
                ? 'Hoàn thành lượt luyện'
                : 'Câu tiếp',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Lượt luyện này không thay đổi điểm bài thi.',
          style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
        ),
      ],
    );
  }

  void _next() {
    final start = questionStart.currentContext;
    if (start != null) {
      final position = Scrollable.of(start).position;
      position.jumpTo(position.minScrollExtent);
    }
    setState(() {
      index++;
      selected = null;
      checked = false;
    });
  }
}
