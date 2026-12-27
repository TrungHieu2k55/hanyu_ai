import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/widgets/async_commit_button.dart';

typedef SaveStudyLevel = Future<void> Function(int level, String operationId);

class StudyLevelButton extends StatelessWidget {
  const StudyLevelButton({required this.level, required this.save, super.key});

  final int level;
  final SaveStudyLevel save;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Đổi cấp học',
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: const Icon(Icons.tune_rounded, size: 18),
      label: Text('HSK $level'),
      onPressed: () => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _StudyLevelDialog(level: level, save: save),
      ),
    ),
  );
}

class _StudyLevelDialog extends StatefulWidget {
  const _StudyLevelDialog({required this.level, required this.save});

  final int level;
  final SaveStudyLevel save;

  @override
  State<_StudyLevelDialog> createState() => _StudyLevelDialogState();
}

class _StudyLevelDialogState extends State<_StudyLevelDialog> {
  late int level = widget.level;
  bool busy = false;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Chọn cấp bắt đầu'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Chọn cấp phù hợp với bạn. Tiến độ ở các cấp khác vẫn được lưu.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (var hsk = 1; hsk <= 6; hsk++)
                ChoiceChip(
                  label: Text('HSK $hsk'),
                  selected: level == hsk,
                  onSelected: busy ? null : (_) => setState(() => level = hsk),
                ),
            ],
          ),
          const SizedBox(height: 16),
          AsyncCommitButton(
            label: 'Học từ HSK $level',
            intentKey: 'home-study-level:$level',
            enabled: level != widget.level,
            onBusyChanged: (value) => setState(() => busy = value),
            describeError: (error) => error is LearnerApiError
                ? onlineError(error)
                : 'Chưa lưu được cấp học. Vui lòng thử lại.',
            onCommit: (id) async {
              await widget.save(level, id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Hủy'),
          ),
        ],
      ),
    ),
  );
}
