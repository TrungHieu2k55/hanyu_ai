import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/learner_surface.dart';

class VocabularyPlacement extends StatefulWidget {
  const VocabularyPlacement({
    required this.api,
    required this.onLevel,
    super.key,
  });
  final LearnerApi api;
  final ValueChanged<int> onLevel;
  @override
  State<VocabularyPlacement> createState() => _VocabularyPlacementState();
}

class _VocabularyPlacementState extends State<VocabularyPlacement> {
  late Future<Json> data = widget.api.get('/v1/study/vocabulary-placement');
  final answers = <int>[];
  Json? result;
  int? selected;
  void _reset() => setState(() {
    answers.clear();
    selected = null;
    result = null;
    data = widget.api.get('/v1/study/vocabulary-placement');
  });
  @override
  Widget build(BuildContext context) => OnlineData(
    future: data,
    retry: _reset,
    content: (packet) {
      final questions = jsonRows(packet, 'questions');
      final finalResult = result;
      if (finalResult != null) {
        return LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Gợi ý HSK ${finalResult['recommended_level']}',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              const Text(
                'Khảo sát nhận biết từ vựng trên học liệu hiện có. Bạn có thể tự chọn cấp khác.',
              ),
              for (final item in jsonRows(finalResult, 'levels'))
                ListTile(
                  title: Text('HSK ${item['level']}'),
                  subtitle: Text(
                    "${item['correct']}/${item['total']} câu đúng",
                  ),
                ),
              FilledButton(
                onPressed: () =>
                    widget.onLevel(finalResult['recommended_level'] as int),
                child: const Text('Xem bài học gợi ý'),
              ),
              TextButton(onPressed: _reset, child: const Text('Khảo sát lại')),
            ],
          ),
        );
      }
      if (questions.isEmpty) return const Text('Chưa đủ học liệu để khảo sát.');
      if (answers.length == questions.length) {
        return OnlineAction(
          label: 'Xem kết quả',
          intent: 'placement:${packet['version']}:${answers.join(',')}',
          submit: (key) async {
            final response = await widget.api.write(
              '/v1/study/vocabulary-placement',
              key,
              {'version': packet['version'], 'answers': answers},
            );
            if (mounted) setState(() => result = response);
          },
        );
      }
      final question = questions[answers.length];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Câu ${answers.length + 1}/${questions.length}'),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: (answers.length + 1) / questions.length,
          ),
          const SizedBox(height: 20),
          LearnerSurface(
            child: Column(
              children: [
                const Text('Chọn nghĩa tiếng Việt'),
                const SizedBox(height: 12),
                Text(
                  question['hanzi'] as String,
                  style: Theme.of(context).textTheme.displayMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final (index, option) in (question['options'] as List).indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: selected == index
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : null,
                ),
                onPressed: () => setState(() => selected = index),
                child: Text(option as String),
              ),
            ),
          FilledButton(
            onPressed: selected == null
                ? null
                : () => setState(() {
                    answers.add(selected!);
                    selected = null;
                  }),
            child: const Text('Tiếp theo'),
          ),
        ],
      );
    },
  );
}
