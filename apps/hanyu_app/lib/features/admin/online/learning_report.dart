import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import 'admin_list.dart';
import 'learning_report_sample.dart';

/// Whether learners come back, remember words and score better. The server
/// sends totals only, and no percentage for groups that are too small.
class AdminLearningReport extends StatefulWidget {
  const AdminLearningReport({
    required this.api,
    required this.openWord,
    required this.openQuestion,
    super.key,
  });

  final LearnerApi api;
  final void Function(String entryId, String hanzi) openWord;
  final void Function(String questionId, String title) openQuestion;

  @override
  State<AdminLearningReport> createState() => _AdminLearningReportState();
}

class _AdminLearningReportState extends State<AdminLearningReport> {
  int days = 30;
  bool sample = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            for (final value in [7, 30, 90])
              ButtonSegment(value: value, label: Text('$value ngày')),
          ],
          selected: {days},
          onSelectionChanged: (value) => setState(() => days = value.single),
        ),
      ),
      const SizedBox(height: 16),
      if (sample) ...[
        _SampleBanner(onClose: () => setState(() => sample = false)),
        const SizedBox(height: 16),
        _report(sampleLearningReport(days, DateTime.now())),
      ] else
        OnlineResource(
          key: ValueKey(days),
          () => widget.api.get(
            '/v1/admin/learning-report',
            query: {'days': '$days'},
          ),
          (data, _) => switch (data['report']) {
            final Json report => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_sparse(report)) ...[
                  _FewLearners(onSample: () => setState(() => sample = true)),
                  const SizedBox(height: 16),
                ],
                _report(report),
              ],
            ),
            _ => const _NotReady(),
          },
        ),
    ],
  );

  static bool _sparse(Json data) =>
      (data['recall'] as Json)['percent'] == null &&
      (data['exams'] as Json)['first_average'] == null;

  Widget _report(Json data) {
    final learners = data['learners'] as Json;
    final recall = data['recall'] as Json;
    final exams = data['exams'] as Json;
    final returning = data['returning'] as Json;
    final total = learners['total'] as int;
    final active = learners['active'] as int;
    final remembered = recall['percent'] as int?;
    final before = recall['previous_percent'] as int?;
    final first = (exams['first_average'] as num?)?.toDouble();
    final latest = (exams['latest_average'] as num?)?.toDouble();

    final tiles = [
      _Figure(
        label: 'Người học',
        value: '$total',
        note: '${learners['new']} người mới trong kỳ',
      ),
      _Figure(
        label: 'Có học trong kỳ',
        value: '$active',
        note: total == 0
            ? 'Chưa có người học'
            : '${(active * 100 / total).round()}% tổng số người học',
      ),
      _Figure(
        label: 'Nhớ đúng khi ôn',
        value: remembered == null ? '—' : '$remembered%',
        note: switch ((remembered, before)) {
          (null, _) => 'Chưa đủ dữ liệu',
          (_, null) => 'Trên ${recall['reviews']} lượt ôn',
          (final int now, final int old) when now == old =>
            'Bằng $days ngày trước đó',
          (final int now, final int old) =>
            '${now > old ? 'Tăng' : 'Giảm'} ${(now - old).abs()} điểm % so với '
                '$days ngày trước đó',
        },
      ),
      _Figure(
        label: 'Điểm thi thử',
        value: first == null || latest == null
            ? '—'
            : '${latest >= first ? '+' : '−'}${_score((latest - first).abs())}',
        note: first == null ? 'Chưa đủ dữ liệu' : 'Lần gần nhất so với lần đầu',
      ),
    ];

    final back = _Section(
      title: 'Quay lại học',
      note:
          'Tính trên mọi người học đã tạo tài khoản đủ lâu, không theo kỳ '
          'đang chọn.',
      child: _Bars(
        rows: [
          for (final (key, label, wait) in [
            ('week', 'Còn học sau 1 tuần', '2 tuần'),
            ('month', 'Còn học sau 1 tháng', '5 tuần'),
          ])
            if (returning[key] case final Json group)
              (
                label: label,
                percent: (group['percent'] as int?)?.toDouble(),
                value: '${group['percent']}%',
                note: group['percent'] == null
                    ? 'Chưa đủ dữ liệu: cần 5 người đã vào app từ $wait, '
                          'hiện có ${group['eligible']}.'
                    : 'Trong ${group['eligible']} người',
              ),
        ],
      ),
    );

    final steps = jsonRows({'items': recall['steps']});
    final memory = _Section(
      title: 'Nhớ từ qua các lần ôn',
      note:
          'Tỷ lệ lượt ôn mà người học tự chấm là còn nhớ. App ôn tốt thì tỷ '
          'lệ này tăng dần.',
      child: steps.every((step) => step['percent'] == null)
          ? _Empty(
              'Chưa đủ dữ liệu: cần 20 lượt ôn của ít nhất 3 người, hiện có '
              '${recall['reviews']} lượt.',
            )
          : _Bars(
              rows: [
                for (final step in steps)
                  (
                    label: switch (step['label']) {
                      '4-5' => 'Lần ôn 4–5',
                      '6+' => 'Lần ôn 6 trở đi',
                      final label => 'Lần ôn $label',
                    },
                    percent: (step['percent'] as int?)?.toDouble(),
                    value: '${step['percent']}%',
                    note: step['percent'] == null
                        ? 'Chưa đủ dữ liệu (${step['reviews']} lượt)'
                        : '${step['reviews']} lượt',
                  ),
              ],
            ),
    );

    final scores = _Section(
      title: 'Điểm thi thử',
      note:
          'So lần thi đầu và lần gần nhất của cùng một người, ở cùng cấp HSK. '
          'Làm lại đúng đề cũ cũng làm điểm tăng.',
      child: first == null || latest == null
          ? _Empty(
              'Chưa đủ dữ liệu: cần 5 người thi ít nhất 2 lần, hiện có '
              '${exams['compared']}.',
            )
          : _Bars(
              rows: [
                (
                  label: 'Lần đầu',
                  percent: first,
                  value: _score(first),
                  note: null,
                ),
                (
                  label: 'Lần gần nhất',
                  percent: latest,
                  value: _score(latest),
                  note:
                      '${exams['improved']}/${exams['compared']} người tăng '
                      'điểm',
                ),
              ],
            ),
    );

    final words = _HardList(
      title: 'Từ hay bị quên',
      empty: 'Chưa có từ nào được từ 3 người ôn trở lên mà vẫn bị quên.',
      rows: [
        for (final row in jsonRows({'items': data['words']}))
          (
            title: '${row['hanzi']}  ${row['pinyin']}',
            subtitle:
                '${row['vietnamese']} · quên ${row['wrong']}/${row['total']} '
                'lượt',
            percent: row['percent'] as int,
            onTap: sample
                ? null
                : () => widget.openWord(
                    row['entry_id'] as String,
                    row['hanzi'] as String,
                  ),
          ),
      ],
    );
    final questions = _HardList(
      title: 'Câu thi hay sai',
      empty: 'Chưa có câu nào được từ 3 người trả lời trở lên mà vẫn bị sai.',
      rows: [
        for (final row in jsonRows({'items': data['questions']}))
          (
            title: row['prompt'] as String,
            subtitle:
                '${row['test_title']} · Câu ${row['position']} · sai '
                '${row['wrong']}/${row['total']} lượt',
            percent: row['percent'] as int,
            onTap: sample
                ? null
                : () => widget.openQuestion(
                    row['question_id'] as String,
                    '${row['position']}. ${row['prompt']}',
                  ),
          ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Larger text needs more room, so it moves to fewer columns sooner.
        final room =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final wide = room >= 760;
        Widget pair(Widget left, Widget right) => wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: left),
                  const SizedBox(width: 24),
                  Expanded(child: right),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [left, const SizedBox(height: 28), right],
              );
        final columns = room >= 800
            ? 4
            : room >= 260
            ? 2
            : 1;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var start = 0; start < tiles.length; start += columns) ...[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + columns; i++) ...[
                      if (i > start) const SizedBox(width: gap),
                      SizedBox(width: width, child: tiles[i]),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 28),
            _Section(
              title: 'Người học mỗi ngày',
              note:
                  'Số người có ôn từ, làm bài, thi, luyện viết hoặc hội thoại '
                  'trong ngày.',
              child: _DailyChart(
                key: ValueKey(data['to']),
                days: [
                  for (final row in jsonRows({'items': data['daily']}))
                    (
                      day: DateTime.parse(row['day'] as String),
                      count: row['active'] as int,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            if (room >= 1200)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: memory),
                  const SizedBox(width: 24),
                  Expanded(child: back),
                  const SizedBox(width: 24),
                  Expanded(child: scores),
                ],
              )
            else
              pair(
                memory,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [back, const SizedBox(height: 28), scores],
                ),
              ),
            const SizedBox(height: 28),
            pair(words, questions),
          ],
        );
      },
    );
  }
}

String _score(double value) {
  final text = value.toStringAsFixed(1);
  return (text.endsWith('.0') ? text.substring(0, text.length - 2) : text)
      .replaceAll('.', ',');
}

String _day(DateTime day) => '${day.day}/${day.month}';

class _FewLearners extends StatelessWidget {
  const _FewLearners({required this.onSample});
  final VoidCallback onSample;

  @override
  Widget build(BuildContext context) => AdminSurface(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Wrap(
      spacing: 16,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Chưa đủ người học để tính các tỷ lệ bên dưới.'),
        OutlinedButton.icon(
          onPressed: onSample,
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Xem với số liệu mẫu'),
        ),
      ],
    ),
  );
}

class _SampleBanner extends StatelessWidget {
  const _SampleBanner({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.tertiaryContainer,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Wrap(
          spacing: 16,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                'SỐ LIỆU MẪU, không phải của người học thật.',
                style: TextStyle(
                  color: colors.onTertiaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: onClose,
              child: const Text('Về số liệu thật'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotReady extends StatelessWidget {
  const _NotReady();

  @override
  Widget build(BuildContext context) => AdminSurface(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Trang này chưa được bật',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          'Người quản lý máy chủ cần chạy tệp '
          '202612270001_admin_learning_effectiveness.sql trên Supabase, rồi '
          'mở lại trang.',
        ),
      ],
    ),
  );
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, required this.note});
  final String label, value, note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return MergeSemantics(
      child: AdminSurface(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              semanticsLabel: value == '—' ? 'chưa có' : null,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.note});
  final String title;
  final String? note;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (note case final text?) ...[
          const SizedBox(height: 2),
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 10),
        AdminSurface(padding: const EdgeInsets.all(16), child: child),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

typedef _Bar = ({String label, double? percent, String value, String? note});

/// Values out of 100 on one shared scale.
class _Bars extends StatelessWidget {
  const _Bars({required this.rows});
  final List<_Bar> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const SizedBox(height: 14),
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(row.label, style: theme.textTheme.bodyMedium),
                    ),
                    if (row.percent != null)
                      Text(
                        row.value,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                // An empty track would read as 0%.
                if (row.percent case final percent?) ...[
                  const SizedBox(height: 4),
                  Container(
                    height: 10,
                    alignment: AlignmentDirectional.centerStart,
                    color: colors.surfaceContainerHighest,
                    child: FractionallySizedBox(
                      widthFactor: (percent / 100).clamp(0.0, 1.0),
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius:
                              const BorderRadiusDirectional.horizontal(
                                end: Radius.circular(4),
                              ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (row.note case final note?) ...[
                  const SizedBox(height: 4),
                  Text(
                    note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

typedef _HardRow = ({
  String title,
  String subtitle,
  int percent,
  VoidCallback? onTap,
});

class _HardList extends StatelessWidget {
  const _HardList({
    required this.title,
    required this.empty,
    required this.rows,
  });
  final String title, empty;
  final List<_HardRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (rows.isEmpty) return _Section(title: title, child: _Empty(empty));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 10),
        AdminSurface(
          child: Column(
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) const Divider(height: 1),
                ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: 16,
                    end: 12,
                  ),
                  title: Text(
                    row.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    row.subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${row.percent}%',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (row.onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                  onTap: row.onTap,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

typedef _DayCount = ({DateTime day, int count});

/// One column per day. The line above it reads out the day under the pointer.
class _DailyChart extends StatefulWidget {
  const _DailyChart({required this.days, super.key});
  final List<_DayCount> days;

  @override
  State<_DailyChart> createState() => _DailyChartState();
}

class _DailyChartState extends State<_DailyChart> {
  static const _axis = 32.0;
  int? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final days = widget.days;
    final peak = days.reduce((a, b) => b.count > a.count ? b : a);
    if (peak.count == 0) {
      return const _Empty('Chưa có ai học trong thời gian này.');
    }
    // An even top keeps the middle gridline on a whole number.
    final top = math.max(2, peak.count + peak.count % 2);
    final shown = selected == null ? null : days[selected!];
    final small = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.2,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          shown == null
              ? 'Cao nhất ${_day(peak.day)}: ${peak.count} người'
              : '${_day(shown.day)}: ${shown.count} người',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final slot = (constraints.maxWidth - _axis) / days.length;
            void point(Offset position) {
              final index = ((position.dx - _axis) / slot).floor();
              final next = index < 0 || index >= days.length ? null : index;
              if (next != selected) setState(() => selected = next);
            }

            return Semantics(
              label:
                  'Biểu đồ số người học mỗi ngày từ ${_day(days.first.day)} đến '
                  '${_day(days.last.day)}. Cao nhất ${peak.count} người vào '
                  '${_day(peak.day)}.',
              child: MouseRegion(
                onHover: (event) => point(event.localPosition),
                onExit: (_) => setState(() => selected = null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (event) => point(event.localPosition),
                  onHorizontalDragUpdate: (event) => point(event.localPosition),
                  child: SizedBox(
                    height: 160,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _ColumnsPainter(
                              counts: [for (final day in days) day.count],
                              top: top,
                              selected: selected,
                              axis: _axis,
                              bar: colors.primary,
                              grid: colors.outlineVariant,
                            ),
                          ),
                        ),
                        for (final (value, y) in [
                          (top, 0.0),
                          (top ~/ 2, 80.0),
                          (0, 160.0),
                        ])
                          Positioned(
                            left: 0,
                            width: _axis - 8,
                            top: y - 8,
                            child: ExcludeSemantics(
                              child: Text(
                                '$value',
                                textAlign: TextAlign.end,
                                textScaler: MediaQuery.textScalerOf(context)
                                    .clamp(maxScaleFactor: 1.2),
                                style: small,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(left: _axis),
            child: Row(
              children: [
                for (final (day, align) in [
                  (days.first, TextAlign.start),
                  (days[days.length ~/ 2], TextAlign.center),
                  (days.last, TextAlign.end),
                ])
                  Expanded(
                    child: Text(
                      _day(day.day),
                      textAlign: align,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context)
                          .clamp(maxScaleFactor: 1.2),
                      style: small,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ColumnsPainter extends CustomPainter {
  const _ColumnsPainter({
    required this.counts,
    required this.top,
    required this.selected,
    required this.axis,
    required this.bar,
    required this.grid,
  });
  final List<int> counts;
  final int top;
  final int? selected;
  final double axis;
  final Color bar, grid;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final part in [0.0, 0.5, 1.0]) {
      final y = size.height * part;
      canvas.drawLine(Offset(axis, y), Offset(size.width, y), line);
    }
    final slot = (size.width - axis) / counts.length;
    final width = math.min(24.0, math.max(1.0, slot - (slot < 6 ? 1 : 2)));
    for (final (index, count) in counts.indexed) {
      if (count == 0) continue;
      final height = size.height * count / top;
      final left = axis + slot * index + (slot - width) / 2;
      final radius = Radius.circular(math.min(4, width / 2));
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, size.height - height, width, height),
          topLeft: radius,
          topRight: radius,
        ),
        Paint()
          ..color = selected == null || selected == index
              ? bar
              : bar.withValues(alpha: 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(_ColumnsPainter old) =>
      old.counts != counts || old.selected != selected || old.bar != bar;
}
