import 'package:flutter/material.dart';

import '../data/word_recall_store.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../domain/path_models.dart';
import 'lesson_mistake_scope.dart';

/// Practice counts and SM-2 self-ratings are deliberately displayed separately.
class WordProgressPanel extends StatefulWidget {
  const WordProgressPanel({
    required this.revisionKey,
    required this.words,
    super.key,
  });
  final String revisionKey;
  final List<PathWord> words;

  @override
  State<WordProgressPanel> createState() => _WordProgressPanelState();
}

class _WordProgressPanelState extends State<WordProgressPanel> {
  Future<WordRecallReport>? _data;

  @override
  void didUpdateWidget(WordProgressPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revisionKey != oldWidget.revisionKey) _data = null;
  }

  String _date(String raw) {
    final local = DateTime.parse(raw).toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final store = LessonMistakeScope.maybeOf(context);
    if (store?.api == null) return const SizedBox.shrink();
    final words = {for (final word in widget.words) word.id: word};
    void reload() {
      final request = store!.recall.read(widget.revisionKey);
      setState(() {
        _data = request;
      });
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: LearnerSurface(
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Tiến độ từng từ'),
            subtitle: const Text('Xem lượt luyện, câu sai và lịch ôn'),
            onExpansionChanged: (open) {
              if (open) {
                reload();
              }
            },
            children: [
              FutureBuilder<WordRecallReport>(
                future: _data,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return TextButton.icon(
                      icon: const Icon(Icons.refresh),
                      onPressed: reload,
                      label: const Text('Chưa cập nhật được. Thử lại'),
                    );
                  }
                  final items = snapshot.data?.items ?? [];
                  if (items.isEmpty) {
                    return const Text('Chưa có dữ liệu luyện từ.');
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (snapshot.data?.cached == true)
                        const Text(
                          'Bản đã lưu · Có thể còn lượt chưa đồng bộ.',
                        ),
                      const Text(
                        'Lật thẻ chỉ tính là đã xem. Chấm thẻ trong bộ ôn để cập nhật lịch.',
                      ),
                      for (final row in items)
                        if (words[row['entry_id']] case final word?) ...[
                          const Divider(height: 24),
                          Text(
                            '${word.hanzi}  ·  ${word.meaning}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            "${row['seen']} lượt · ${row['correct']} đúng · ${row['incorrect']} sai",
                          ),
                          if (row['last_attempt'] case final String at)
                            Text('Luyện gần nhất ${_date(at)}'),
                          if (row['last_quality'] case final int quality)
                            Text(
                              'Tự đánh giá · ${switch (quality) {
                                0 => 'Quên',
                                3 => 'Khó',
                                4 => 'Nhớ',
                                _ => 'Dễ',
                              }}',
                            ),
                          if (row['due_at'] case final String due)
                            Text('Lịch ôn · ${_date(due)}'),
                        ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
