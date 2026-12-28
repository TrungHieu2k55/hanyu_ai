import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/async_commit_button.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/unsaved_changes_guard.dart';

/// The daily new-word target. Home shows the progress towards it.
class DailyWordTarget extends StatelessWidget {
  const DailyWordTarget({required this.api, super.key});
  final LearnerApi api;

  @override
  Widget build(BuildContext context) => OnlineResource(
    () => api.get('/v1/study/vocabulary-plan'),
    (plan, _) => _DailyWordTargetForm(api: api, plan: plan),
  );
}

class _DailyWordTargetForm extends StatefulWidget {
  const _DailyWordTargetForm({required this.api, required this.plan});
  final LearnerApi api;
  final Json plan;

  @override
  State<_DailyWordTargetForm> createState() => _DailyWordTargetFormState();
}

class _DailyWordTargetFormState extends State<_DailyWordTargetForm> {
  static const _fewest = 5, _most = 50;
  static const _presets = [5, 10, 15, 20, 30];

  late Json plan = widget.plan;
  late int target = saved;
  bool saving = false;

  int get saved => plan['target'] as int;

  Future<void> _save(String key) async {
    final chosen = target;
    final updated = await widget.api.write('/v1/study/vocabulary-plan', key, {
      'target': chosen,
    }, method: 'PUT');
    if (!mounted) return;
    setState(() => plan = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã đặt mục tiêu $chosen từ mỗi ngày.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: context.hanyu.muted);
    return UnsavedChangesGuard(
      dirty: target != saved,
      busy: saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LearnerSurface(child: _today(hint)),
          const SizedBox(height: 16),
          LearnerSurface(
            child: plan['target_editable'] == true
                ? _choose(hint)
                : Text('Mục tiêu hiện tại là $saved từ mới mỗi ngày.'),
          ),
          const SizedBox(height: 16),
          LearnerSurface(child: _collection(hint)),
        ],
      ),
    );
  }

  Widget _today(TextStyle? hint) {
    final count = plan['new_saved'] as int? ?? 0;
    final left = saved - count;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Hôm nay'),
        const SizedBox(height: 8),
        Text(
          'Đã lưu $count/$saved từ mới',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: (count / saved).clamp(0, 1).toDouble()),
        const SizedBox(height: 8),
        Text(
          left > 0
              ? 'Còn $left từ. Tra từ rồi bấm Lưu vào bộ ôn để tính vào mục tiêu.'
              : 'Bạn đã đạt mục tiêu hôm nay.',
          style: hint,
        ),
      ],
    );
  }

  Widget _choose(TextStyle? hint) {
    final type = Theme.of(context).textTheme;
    void change(int value) => setState(() => target = value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Số từ mới mỗi ngày'),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.outlined(
              tooltip: 'Bớt một từ',
              onPressed: target > _fewest ? () => change(target - 1) : null,
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '$target từ',
                  textAlign: TextAlign.center,
                  style: type.headlineMedium?.copyWith(
                    color: context.hanyu.heading,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            IconButton.outlined(
              tooltip: 'Thêm một từ',
              onPressed: target < _most ? () => change(target + 1) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Khoảng ${target * 7} từ mỗi tuần',
          textAlign: TextAlign.center,
          style: hint,
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final value in _presets)
              ChoiceChip(
                label: Text('$value'),
                tooltip: '$value từ mỗi ngày',
                selected: target == value,
                onSelected: (_) => change(value),
              ),
          ],
        ),
        const SizedBox(height: 12),
        AsyncCommitButton(
          label: 'Lưu mục tiêu',
          intentKey: 'daily:$saved:$target',
          enabled: target != saved,
          onCommit: _save,
          onBusyChanged: (value) => setState(() => saving = value),
          describeError: onlineError,
        ),
      ],
    );
  }

  Widget _collection(TextStyle? hint) {
    final total = plan['saved'] as int? ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Bộ từ của bạn'),
        const SizedBox(height: 8),
        if (total == 0)
          Text('Chưa có từ nào. Lưu từ đầu tiên để bắt đầu ôn.', style: hint)
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Count(total, 'Đã lưu'),
              _Count(plan['strong'] as int, 'Nhớ tốt'),
              _Count(plan['difficult'] as int, 'Cần củng cố'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Nhớ tốt: nhớ từ 2 lần ôn liền, lần cuối chấm Nhớ hoặc Dễ. '
            'Cần củng cố: lần ôn cuối chấm Quên.',
            style: hint,
          ),
        ],
      ],
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.value, this.label);
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: type.headlineSmall?.copyWith(
              color: context.hanyu.heading,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(label, textAlign: TextAlign.center, style: type.bodyMedium),
        ],
      ),
    );
  }
}
