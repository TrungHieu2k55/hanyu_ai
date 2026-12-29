import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/status_panel.dart';
import '../domain/lesson_mistake.dart';
import 'lesson_mistake_scope.dart';
import 'lesson_word_practice.dart';

class LessonMistakeBook extends StatefulWidget {
  const LessonMistakeBook({required this.soundEnabled, super.key});
  final bool soundEnabled;

  @override
  State<LessonMistakeBook> createState() => _LessonMistakeBookState();
}

class _LessonMistakeBookState extends State<LessonMistakeBook> {
  late Future<List<LessonMistake>> _entries = _load();

  Future<List<LessonMistake>> _load() async =>
      await LessonMistakeScope.maybeOf(context)?.read() ?? [];

  void _reload() {
    final entries = _load();
    setState(() {
      _entries = entries;
    });
  }

  Future<void> _practice(List<LessonMistake> entries) async {
    await openSavedLessonMistakes(
      context,
      entries: entries,
      soundEnabled: widget.soundEnabled,
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = context.hanyu;
    return FutureBuilder<List<LessonMistake>>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator(
            semanticsLabel: 'Đang tải lỗi luyện từ',
          );
        }
        if (snapshot.hasError) {
          return StatusPanel(
            icon: Icons.warning_amber_outlined,
            title: 'Chưa đọc được lỗi luyện từ',
            message: 'Tải lại để mở các câu đã lưu.',
            actionLabel: 'Thử lại',
            onAction: _reload,
          );
        }
        final entries = snapshot.data ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Lỗi luyện từ', style: theme.titleLarge),
            ),
            const SizedBox(height: 4),
            Text(
              entries.isEmpty
                  ? 'Câu sai trong các lượt luyện từ sẽ tự lưu ở đây.'
                  : 'Đã lưu trên thiết bị này.',
              style: theme.bodyMedium?.copyWith(color: colors.muted),
            ),
            for (final kind in LessonMistakeKind.values)
              if (entries.where((row) => row.kind == kind).toList()
                  case final group when group.isNotEmpty) ...[
                const SizedBox(height: 12),
                LearnerSurface(
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(kind.label, style: theme.titleMedium),
                        Text(
                          '${group.where((item) => !item.resolved).length} cần luyện · ${group.where((item) => item.resolved).length} đã sửa',
                          style: theme.bodyMedium?.copyWith(
                            color: colors.muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => _practice(
                            group.where((item) => !item.resolved).isNotEmpty
                                ? group.where((item) => !item.resolved).toList()
                                : group,
                          ),
                          icon: const Icon(Icons.replay_outlined),
                          label: Text('Luyện lỗi ${kind.label.toLowerCase()}'),
                        ),
                        const SizedBox(height: 8),
                        for (final entry in group) ...[
                          Divider(height: 1, color: colors.border),
                          ExpansionTile(
                            key: PageStorageKey(entry.key),
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: const EdgeInsets.only(bottom: 8),
                            expandedCrossAxisAlignment:
                                CrossAxisAlignment.stretch,
                            title: Text(
                              entry.word.hanzi,
                              style: theme.titleMedium?.copyWith(
                                fontFamily: 'Noto Sans SC',
                              ),
                            ),
                            subtitle: Text(
                              '${entry.word.pinyin} · ${entry.word.meaning}${entry.resolved ? ' · Đã sửa' : ''}',
                            ),
                            children: [
                              if (entry.revisionKey case final revision?)
                                Text('Bài học · $revision'),
                              Text('Bạn chọn ${entry.chosen}'),
                              Text('Đáp án ${entry.correct}'),
                              const SizedBox(height: 8),
                              OutlinedButton(
                                onPressed: () => _practice([entry]),
                                child: const Text('Luyện câu này'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
          ],
        );
      },
    );
  }
}
