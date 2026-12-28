import 'package:flutter/material.dart';

import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';

typedef TodayTask = ({
  String title,
  String? detail,

  /// Null when there is nothing to do, so the task is not counted.
  bool? done,
  VoidCallback onTap,
});

/// The few things to do today, in the order to do them.
class TodayChecklist extends StatelessWidget {
  const TodayChecklist({required this.tasks, super.key});

  final List<TodayTask> tasks;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final counted = tasks.where((task) => task.done != null);
    final finished = counted.where((task) => task.done!).length;
    final next = tasks.where((task) => task.done == false).firstOrNull;
    return LearnerSurface(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Việc hôm nay',
                        style: type.titleMedium?.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (counted.isNotEmpty)
                    Text(
                      'Xong $finished/${counted.length}',
                      style: type.bodyMedium?.copyWith(
                        color: finished == counted.length
                            ? colors.success
                            : colors.muted,
                      ),
                    ),
                ],
              ),
            ),
            if (counted.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                // The text above already says how many are done.
                child: ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: finished / counted.length,
                    minHeight: 6,
                    color: colors.success,
                  ),
                ),
              ),
            for (final (index, task) in tasks.indexed) ...[
              if (index > 0)
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.border,
                ),
              InkWell(
                onTap: task.onTap,
                borderRadius: index == tasks.length - 1
                    ? const BorderRadius.vertical(bottom: Radius.circular(20))
                    : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          switch (task.done) {
                            true => Icons.check_circle,
                            false => Icons.radio_button_unchecked,
                            null => Icons.remove_circle_outline,
                          },
                          color: switch (task.done) {
                            true => colors.success,
                            false when identical(task, next) =>
                              colors.interactive,
                            _ => colors.muted,
                          },
                          semanticLabel: switch (task.done) {
                            true => 'Đã xong',
                            false => 'Chưa xong',
                            null => null,
                          },
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                task.title,
                                style: type.bodyLarge?.copyWith(
                                  height: 1.3,
                                  color: task.done == false
                                      ? colors.ink
                                      : colors.muted,
                                  fontWeight: identical(task, next)
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              if (task.detail case final detail?)
                                Text(
                                  detail,
                                  style: type.bodyMedium?.copyWith(
                                    height: 1.35,
                                    color: colors.muted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.chevron_right, color: colors.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
