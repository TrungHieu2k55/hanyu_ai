import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/status_panel.dart';

class OnlineActivityHistory extends StatefulWidget {
  const OnlineActivityHistory({required this.api, super.key});

  final LearnerApi api;

  @override
  State<OnlineActivityHistory> createState() => _OnlineActivityHistoryState();
}

class _OnlineActivityHistoryState extends State<OnlineActivityHistory> {
  late Future<Json> first = widget.api.get('/v1/activities');
  final extra = <Json>[];
  String? cursor;
  bool hasLoadedMore = false;
  bool loadingMore = false;
  String? error;

  Future<void> loadMore(String next) async {
    if (loadingMore) return;
    setState(() {
      loadingMore = true;
      error = null;
    });
    try {
      final page = await widget.api.get(
        '/v1/activities',
        query: {'cursor': next},
      );
      if (!mounted) return;
      setState(() {
        extra.addAll(jsonRows(page));
        cursor = page['next_cursor'] as String?;
        hasLoadedMore = true;
      });
    } catch (problem) {
      if (mounted) setState(() => error = onlineError(problem));
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) => OnlineData(
    future: first,
    retry: () => setState(() => first = widget.api.get('/v1/activities')),
    content: (data) {
      final groups = <String, List<Json>>{};
      for (final row in [...jsonRows(data), ...extra]) {
        groups.putIfAbsent(row['local_day'] as String, () => []).add(row);
      }
      if (groups.isEmpty) {
        return const StatusPanel(
          icon: Icons.history,
          title: 'Chưa có hoạt động đã lưu',
          message: 'Kết quả ôn từ, luyện chữ và thi thử sẽ xuất hiện ở đây.',
        );
      }
      final next = hasLoadedMore ? cursor : data['next_cursor'] as String?;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '30 ngày gần đây',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final day in groups.entries) ...[
            const SizedBox(height: 16),
            _ActivityDay(day: day.key, items: day.value),
          ],
          if (error case final message?) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(message)),
          ],
          if (next != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: loadingMore ? null : () => loadMore(next),
              child: Text(loadingMore ? 'Đang tải…' : 'Xem thêm hoạt động'),
            ),
          ],
        ],
      );
    },
  );
}

class _ActivityDay extends StatelessWidget {
  const _ActivityDay({required this.day, required this.items});

  final String day;
  final List<Json> items;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final date = DateTime.tryParse(day);
    final label = date == null ? day : '${date.day}/${date.month}/${date.year}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            label,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: colors.interactive),
          ),
        ),
        const SizedBox(height: 8),
        LearnerSurface(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              for (final (index, row) in items.indexed) ...[
                if (index != 0) Divider(height: 1, color: colors.border),
                _ActivityRow(row: row),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.row});

  final Json row;

  @override
  Widget build(BuildContext context) {
    final (title, icon) = switch (row['kind']) {
      'review' => ('Ôn từ vựng', Icons.style_outlined),
      'quiz' => ('Luyện thứ tự nét', Icons.edit_outlined),
      'prediction' => ('Nhận diện chữ viết', Icons.draw_outlined),
      'roleplay' => ('Hội thoại', Icons.chat_bubble_outline_rounded),
      'test' => ('Thi thử', Icons.assignment_outlined),
      _ => ('Hoạt động học', Icons.school_outlined),
    };
    // The activities API groups dates by Asia/Ho_Chi_Minh.
    final instant = DateTime.tryParse(row['occurred_at'] as String? ?? '');
    final local = instant?.toUtc().add(const Duration(hours: 7));
    final time = local == null
        ? null
        : '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final colors = context.hanyu;
    return ListTile(
      minTileHeight: 60,
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.soft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(icon, color: colors.interactive, size: 20),
        ),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: time == null ? null : Text(time),
    );
  }
}
