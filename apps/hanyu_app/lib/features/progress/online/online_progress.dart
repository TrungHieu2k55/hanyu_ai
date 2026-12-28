import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_learner_menu.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../extended_learning/online/online_study.dart';
import 'online_activity_history.dart';

class OnlineProgress extends StatefulWidget {
  const OnlineProgress({
    super.key,
    required this.api,
    required this.onReview,
    required this.onLookup,
    this.soundEnabled = true,
  });

  final LearnerApi api;
  final bool soundEnabled;
  final VoidCallback onReview, onLookup;

  @override
  State<OnlineProgress> createState() => _OnlineProgressState();
}

class _OnlineProgressState extends State<OnlineProgress> {
  late Future<Json> progress = widget.api.get('/v1/dashboard', reuseTab: true);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OnlineData(
        future: progress,
        retry: () => setState(() {
          progress = widget.api.get('/v1/dashboard');
        }),
        content: (data) => _ProgressOverview(
          data: data,
          onReview: widget.onReview,
          onLookup: widget.onLookup,
        ),
      ),
      const SizedBox(height: 20),
      OnlineLearnerMenu(
        title: 'Xem lại và cải thiện',
        items: [
          (
            const ToneIcon(Icons.history_rounded, tone: HanyuTone.indigo),
            'Lịch sử học',
            'Các hoạt động trong 30 ngày qua',
            OnlineActivityHistory(api: widget.api),
          ),
          (
            const ToneIcon(Icons.auto_stories_rounded, tone: HanyuTone.rose),
            'Sổ lỗi cá nhân',
            'Luyện lại từ và câu thi làm sai',
            OnlineStudyMistakes(
              api: widget.api,
              soundEnabled: widget.soundEnabled,
            ),
          ),
        ],
      ),
    ],
  );
}

class _ProgressOverview extends StatelessWidget {
  const _ProgressOverview({
    required this.data,
    required this.onReview,
    required this.onLookup,
  });
  final Json data;
  final VoidCallback onReview, onLookup;

  @override
  Widget build(BuildContext context) {
    final saved = data['saved_words'] as int;
    final studied = data['studied_words'] as int;
    final streak = data['current_streak'] as int;
    final longest = data['longest_streak'] as int?;
    final reviews = data['review_count'] as int;
    final end = DateTime.tryParse(data['to'] as String? ?? '');
    final days = (data['active_days'] as List?)?.cast<String>().toSet();
    final colors = context.hanyu;
    final type = Theme.of(context).textTheme;
    final hasWords = saved > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LearnerHero(
          glyph: '进',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nhịp học của bạn',
                style: type.titleMedium?.copyWith(color: onBrandMuted),
              ),
              const SizedBox(height: 10),
              if (streak > 0)
                StudyStreak(streak)
              else
                Text(
                  'Bắt đầu chuỗi hôm nay',
                  style: type.titleLarge?.copyWith(color: onBrand),
                ),
              if (longest != null && longest > streak) ...[
                const SizedBox(height: 6),
                Text(
                  'Kỷ lục của bạn là $longest ngày',
                  style: const TextStyle(color: onBrandMuted),
                ),
              ],
              if (end != null && days != null) ...[
                const SizedBox(height: 18),
                _StudyWeek(end: end, days: days),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionTitle('Bộ từ của bạn'),
        const SizedBox(height: 10),
        LearnerSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, (value, label, tone)) in [
                      (saved, 'Đã lưu', HanyuTone.teal),
                      (studied, 'Đã ôn', HanyuTone.green),
                      (saved - studied, 'Chưa ôn', HanyuTone.amber),
                    ].indexed) ...[
                      if (index > 0) const SizedBox(width: 8),
                      Expanded(child: _WordStat(value, label, tone)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (hasWords)
                LinearProgressIndicator(
                  value: studied / saved,
                  semanticsLabel: 'Tỷ lệ từ đã ôn',
                  minHeight: 7,
                  backgroundColor: colors.soft,
                  borderRadius: BorderRadius.circular(8),
                )
              else
                Divider(height: 1, color: colors.border),
              const SizedBox(height: 14),
              Text(
                !hasWords
                    ? 'Bắt đầu bộ ôn của bạn'
                    : studied == 0
                    ? 'Sẵn sàng ôn từ'
                    : 'Đã ôn $studied trong $saved từ',
                style: type.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                !hasWords
                    ? 'Tra một từ rồi lưu lại để bắt đầu ôn theo lịch.'
                    : 'Mỗi lần tự đánh giá sẽ cập nhật lịch ôn của từ đó.',
                style: type.bodyMedium?.copyWith(color: colors.muted),
              ),
              if (reviews > 0) ...[
                const SizedBox(height: 10),
                Text('$reviews lượt đánh giá', style: type.titleSmall),
                Text(
                  'Trong 30 ngày gần đây',
                  style: type.bodyMedium?.copyWith(color: colors.muted),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: hasWords ? onReview : onLookup,
                icon: Icon(
                  hasWords ? Icons.style_outlined : Icons.search_rounded,
                ),
                label: Text(
                  !hasWords
                      ? 'Tra từ'
                      : studied == 0
                      ? 'Vào Ôn tập'
                      : 'Xem lịch ôn',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WordStat extends StatelessWidget {
  const _WordStat(this.value, this.label, this.tone);
  final int value;
  final String label;
  final HanyuTone tone;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = tone.of(context);
    final type = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Column(
          children: [
            Text(
              '$value',
              style: type.headlineSmall?.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: type.bodyMedium?.copyWith(color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyWeek extends StatelessWidget {
  const _StudyWeek({required this.end, required this.days});
  final DateTime end;
  final Set<String> days;

  @override
  Widget build(BuildContext context) {
    final dates = List.generate(
      7,
      (index) => DateTime.utc(end.year, end.month, end.day - 6 + index),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final date in dates) Expanded(child: _day(context, date)),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Đã học ${days.length}/7 ngày gần nhất',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: onBrandMuted),
        ),
      ],
    );
  }

  Widget _day(BuildContext context, DateTime date) {
    final active = days.contains(date.toIso8601String().split('T').first);
    final today = date == DateTime.utc(end.year, end.month, end.day);
    final weekday = date.weekday == 7 ? 'CN' : 'T${date.weekday + 1}';
    return Semantics(
      label: '${date.day}/${date.month}, ${active ? "đã học" : "chưa học"}',
      excludeSemantics: true,
      child: Column(
        children: [
          Text(
            weekday,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: onBrandMuted),
          ),
          const SizedBox(height: 6),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? onBrandMuted : onBrand.withValues(alpha: 0.09),
              border: today ? Border.all(color: onBrand, width: 2) : null,
            ),
            alignment: Alignment.center,
            child: active
                ? const Icon(Icons.check_rounded, size: 20, color: brandTeal)
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${date.day}',
                      style: const TextStyle(color: onBrand),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
