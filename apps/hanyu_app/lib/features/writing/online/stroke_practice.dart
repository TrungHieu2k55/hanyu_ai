part of 'online_writing.dart';

class _StrokeQuiz extends StatefulWidget {
  const _StrokeQuiz({
    required this.api,
    required this.gloss,
    required this.revision,
    required this.guide,
    this.focus,
  });

  final LearnerApi api;
  final Future<RecognitionGloss> gloss;
  final String? revision;
  final List<List<Offset>> guide;
  // Original zero-based stroke indices for a separate, unscored drill.
  final List<int>? focus;

  @override
  State<_StrokeQuiz> createState() => _StrokeQuizState();
}

class _StrokeQuizState extends State<_StrokeQuiz>
    with SingleTickerProviderStateMixin {
  final drawn = <List<Offset>>[];
  final errors = <int, List<StrokeFeedback>>{};
  final helped = <int>{};
  final time = Stopwatch()..start();
  late final preview = AnimationController(vsync: this);
  late final order =
      widget.focus ?? List.generate(widget.guide.length, (i) => i);
  final anchor = GlobalKey();
  int completed = 0;
  int attempt = 0;
  bool memory = false;
  bool hint = false;
  bool writing = false;
  List<Offset>? rejected;
  Json? result;

  int get current => order[completed];
  int get mistakes => errors.values.fold(0, (n, list) => n + list.length);
  bool get done => completed == order.length;
  bool get drill => widget.focus != null;

  @override
  void dispose() {
    preview.dispose();
    super.dispose();
  }

  void start(Offset point) {
    if (done || writing) return;
    preview.stop();
    setState(() {
      rejected = null;
      writing = true;
      drawn.add([point]);
    });
  }

  void check() {
    if (!writing) return;
    final status = assessStroke(drawn.last, widget.guide[current]);
    setState(() {
      writing = false;
      if (status == StrokeFeedback.accepted) {
        completed++;
        hint = false;
        if (done) {
          time.stop();
          revealTop();
        }
      } else {
        (errors[current] ??= []).add(status);
        rejected = drawn.removeLast();
      }
    });
  }

  void revealTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(anchor.currentContext!);
    });
  }

  void restart({bool fromMemory = false}) {
    preview.stop();
    setState(() {
      drawn.clear();
      errors.clear();
      helped.clear();
      completed = 0;
      attempt++;
      hint = writing = false;
      memory = fromMemory;
      rejected = null;
      result = null;
      time.stop();
      time.reset();
      time.start();
    });
    revealTop();
  }

  void showStroke() {
    setState(() {
      hint = true;
      helped.add(current);
    });
    preview.duration = const Duration(milliseconds: 1050);
    preview.forward(from: 0);
  }

  void watch() {
    final resume = time.isRunning;
    time.stop();
    showDialog<void>(
      context: context,
      builder: (_) => _StrokePlayer(guide: widget.guide),
    ).then((_) {
      if (mounted && resume && !done) time.start();
    });
  }

  void repeat(List<int> indices) => openOnlinePage(
    context,
    'Luyện riêng từng nét',
    _StrokeQuiz(
      api: widget.api,
      gloss: widget.gloss,
      revision: null,
      guide: widget.guide,
      focus: indices,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (done) return _summary(context);
    final palette = context.hanyu;
    final text = Theme.of(context).textTheme;
    final total = widget.guide.length;
    final correction = rejected != null;
    final shown = hint || correction;
    final lines = drill
        ? [...widget.guide.take(current), ...drawn.skip(completed)]
        : drawn;
    return Column(
      key: anchor,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WritingMeaning(gloss: widget.gloss),
        Row(
          children: [
            Expanded(
              child: Text(
                'Nét ${current + 1} / $total',
                style: text.titleLarge?.copyWith(color: palette.heading),
              ),
            ),
            TextButton.icon(
              onPressed: writing ? null : watch,
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Xem cách viết'),
            ),
          ],
        ),
        LinearProgressIndicator(
          value: completed / order.length,
          minHeight: 5,
          borderRadius: BorderRadius.circular(8),
        ),
        const SizedBox(height: 12),
        if (drill)
          Text(
            'Lượt ${completed + 1}/${order.length} · Chỉ viết nét màu xanh từ chấm tròn.',
          )
        else if (memory && !shown)
          const Text('Tự viết theo trí nhớ. Dùng gợi ý nếu quên vị trí.')
        else
          Text(
            shown
                ? 'Đặt bút ở chấm tròn, kéo theo nét màu xanh.'
                : 'Viết theo nét mờ. Chạm “Hiện nét mẫu” để xem hướng bút.',
          ),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: preview,
          builder: (_, _) => HandwritingPad(
            strokes: lines,
            overlay: _GuidePainter(
              strokes: widget.guide,
              completed: current,
              showGridModel: !memory || shown,
              highlight: shown || drill,
              fraction: preview.isAnimating ? preview.value : 1,
              color: palette.interactive,
              muted: palette.muted,
              error: palette.danger,
              rejected: rejected,
            ),
            onStart: start,
            onUpdate: (point) {
              if (writing) setState(() => drawn.last.add(point));
            },
            onEnd: check,
          ),
        ),
        const SizedBox(height: 10),
        if (correction)
          Semantics(
            liveRegion: true,
            child: LearnerSurface(
              padding: const EdgeInsets.all(12),
              color: palette.dangerSurface,
              child: Text(
                _advice(errors[current]!.last),
                style: text.bodyMedium?.copyWith(color: palette.danger),
              ),
            ),
          )
        else if (completed > 0)
          Text(
            'Đúng rồi! Tiếp tục nét ${current + 1}.',
            style: text.bodyMedium?.copyWith(color: palette.success),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: writing ? null : showStroke,
          icon: Icon(hint ? Icons.replay : Icons.gesture),
          label: Text(hint ? 'Xem lại nét này' : 'Hiện nét mẫu'),
        ),
        if (!drill) ...[
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự viết từ trí nhớ'),
            value: memory,
            onChanged: writing
                ? null
                : (value) => setState(() {
                    memory = value;
                    hint = false;
                    rejected = null;
                  }),
          ),
        ],
        Text(
          '$mistakes lỗi · ${helped.length} gợi ý',
          style: text.bodySmall?.copyWith(color: palette.muted),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _summary(BuildContext context) {
    final revision = widget.revision;
    final palette = context.hanyu;
    final text = Theme.of(context).textTheme;
    final weak = order
        .where((i) => errors.containsKey(i) || helped.contains(i))
        .toList();
    final independent = order.length - weak.length;
    final score = result?['score'];
    return Column(
      key: anchor,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WritingMeaning(gloss: widget.gloss),
        const SizedBox(height: 12),
        LearnerSurface(
          color: palette.soft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                drill
                    ? 'Đã luyện xong ${order.length} nét'
                    : 'Đã viết đủ ${order.length} nét',
                style: text.titleLarge?.copyWith(
                  color: palette.heading,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$independent/${order.length} nét đúng ngay lần đầu, không xem gợi ý.',
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: independent / order.length,
                backgroundColor: palette.surface,
                minHeight: 6,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 10),
              Text(
                '$mistakes lỗi   ·   ${helped.length} gợi ý   ·   ${time.elapsed.inSeconds} giây',
                style: text.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'So sánh chữ viết',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            TextButton.icon(
              onPressed: watch,
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Xem mẫu'),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _Specimen(
                label: 'Bạn viết',
                strokes: drill
                    ? [
                        for (final (i, line) in widget.guide.indexed)
                          order.contains(i) ? drawn[order.indexOf(i)] : line,
                      ]
                    : drawn,
                highlighted: weak,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Specimen(
                label: 'Chữ mẫu',
                strokes: widget.guide,
                highlighted: weak,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (weak.isNotEmpty) ...[
          Text(
            'Nét cần luyện thêm',
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          for (final i in weak)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: palette.warmSurface,
                foregroundColor: palette.warm,
                child: Text('${i + 1}'),
              ),
              title: Text(
                errors[i] == null ? 'Đã dùng gợi ý' : _advice(errors[i]!.last),
              ),
              subtitle: errors[i] == null
                  ? null
                  : Text('${errors[i]!.length} lần viết sai'),
              trailing: drill ? null : const Icon(Icons.chevron_right),
              onTap: drill ? null : () => repeat([i]),
            ),
        ] else
          Text(
            drill
                ? 'Đã viết đúng các nét cần ôn. Quay lại để thử cả chữ.'
                : memory
                ? 'Bạn đã viết đúng từng nét từ trí nhớ. Thử sức với chữ tiếp theo nhé.'
                : 'Bạn đã tự viết đúng từng nét. Thử viết lại trên ô trống nhé.',
          ),
        const SizedBox(height: 12),
        if (!drill && weak.isNotEmpty) ...[
          FilledButton.icon(
            onPressed: () => repeat(weak),
            icon: const Icon(Icons.gesture),
            label: Text('Luyện riêng ${weak.length} nét'),
          ),
          const SizedBox(height: 8),
        ],
        if (revision != null && result == null) ...[
          OnlineAction(
            label: 'Lưu kết quả luyện nét',
            intent: 'quiz:$revision:$attempt:${time.elapsedMilliseconds}',
            submit: (key) async {
              final saved = await widget.api.write(
                '/v1/handwriting/quiz-attempts',
                key,
                {
                  'character_revision_id': revision,
                  'completed_strokes': completed,
                  'mistakes': mistakes,
                  'hints': helped.length,
                  'duration_ms': time.elapsedMilliseconds,
                },
              );
              if (mounted) setState(() => result = saved);
            },
          ),
          const SizedBox(height: 8),
        ],
        if (score != null)
          Text('Điểm luyện nét $score/100', style: text.titleLarge),
        if (drill)
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Về kết quả cả chữ'),
          )
        else if (revision == null || result != null)
          FilledButton.icon(
            onPressed: () => restart(fromMemory: true),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Tự viết trên ô trống'),
          ),
        if (revision == null || result != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => restart(fromMemory: memory),
            child: const Text('Luyện lại'),
          ),
        ],
        if (!drill && (revision == null || result != null))
          TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.grid_view_rounded),
            label: const Text('Chọn chữ khác'),
          ),
        if (revision == null && !drill) ...[
          const SizedBox(height: 8),
          Text(
            'Kết quả chỉ hiển thị trong lượt luyện này.',
            style: text.bodySmall?.copyWith(color: palette.muted),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

class _WritingMeaning extends StatelessWidget {
  const _WritingMeaning({required this.gloss});
  final Future<RecognitionGloss> gloss;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final text = Theme.of(context).textTheme;
    return FutureBuilder<RecognitionGloss>(
      future: gloss,
      builder: (_, state) {
        final word = state.data;
        if (word == null && !state.hasError) {
          return const Text('Đang tra nghĩa…');
        }
        return Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (word != null && word.pinyin.isNotEmpty)
              Text(
                word.pinyin,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.interactive,
                ),
              ),
            Text(
              word?.meaning ?? 'Chưa tra được nghĩa tiếng Việt',
              style: text.bodyLarge?.copyWith(color: colors.heading),
            ),
          ],
        );
      },
    );
  }
}

String _advice(StrokeFeedback feedback) => switch (feedback) {
  StrokeFeedback.tooShort => 'Nét quá ngắn. Kéo bút hết đường mẫu.',
  StrokeFeedback.start => 'Bắt đầu ở chấm tròn màu xanh.',
  StrokeFeedback.end => 'Đưa bút đến đúng điểm cuối của nét mẫu.',
  StrokeFeedback.direction => 'Bạn viết ngược chiều. Bắt đầu từ chấm tròn.',
  StrokeFeedback.shape => 'Nét bị lệch. Đi chậm ở chỗ cong hoặc gấp.',
  StrokeFeedback.accepted => 'Đúng nét.',
};

// Display both samples on the same grid and at the same scale.
class _Specimen extends StatelessWidget {
  const _Specimen({
    required this.label,
    required this.strokes,
    required this.highlighted,
  });
  final String label;
  final List<List<Offset>> strokes;
  final List<int> highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            painter: WritingGridPainter(const [], colors),
            foregroundPainter: _GuidePainter(
              strokes: strokes,
              completed: strokes.length,
              highlight: false,
              showGridModel: false,
              color: colors.interactive,
              muted: colors.muted,
              error: colors.warm,
              marked: highlighted,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: Theme.of(context).textTheme.labelLarge),
      ],
    );
  }
}

class _StrokePlayer extends StatefulWidget {
  const _StrokePlayer({required this.guide});
  final List<List<Offset>> guide;
  @override
  State<_StrokePlayer> createState() => _StrokePlayerState();
}

class _StrokePlayerState extends State<_StrokePlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController play;
  static const step = Duration(milliseconds: 1100);

  @override
  void initState() {
    super.initState();
    play = AnimationController(
      vsync: this,
      duration: step * widget.guide.length,
    )..forward();
  }

  @override
  void dispose() {
    play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final count = widget.guide.length;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: AnimatedBuilder(
            animation: play,
            builder: (_, _) {
              final position = play.value * count;
              final index = position.floor().clamp(0, count - 1);
              void go(int i) {
                play.stop();
                // Stop in the dwell interval, before the next stroke starts.
                play.value = i == count - 1 ? 1 : (i + .9) / count;
                setState(() {});
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Thứ tự nét',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng mẫu',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(
                      painter: WritingGridPainter(const [], colors),
                      foregroundPainter: _GuidePainter(
                        strokes: widget.guide,
                        completed: index,
                        highlight: true,
                        showGridModel: true,
                        fraction: (position - index) * 1.25,
                        color: colors.interactive,
                        muted: colors.muted,
                        error: colors.danger,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(child: Text('Nét ${index + 1} / $count')),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        tooltip: 'Nét trước',
                        onPressed: index > 0 ? () => go(index - 1) : null,
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                      IconButton.filled(
                        tooltip: play.isAnimating
                            ? 'Tạm dừng'
                            : play.isCompleted
                            ? 'Phát lại'
                            : 'Phát tiếp',
                        onPressed: () => setState(() {
                          if (play.isAnimating) {
                            play.stop();
                          } else {
                            play.forward(
                              from: play.isCompleted ? 0 : play.value,
                            );
                          }
                        }),
                        icon: Icon(
                          play.isAnimating
                              ? Icons.pause_rounded
                              : play.isCompleted
                              ? Icons.replay
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Nét sau',
                        onPressed: index < count - 1
                            ? () => go(index + 1)
                            : null,
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Quay lại viết'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GuidePainter extends CustomPainter {
  const _GuidePainter({
    required this.strokes,
    required this.completed,
    required this.showGridModel,
    required this.highlight,
    required this.color,
    required this.muted,
    required this.error,
    this.rejected,
    this.fraction = 1,
    this.marked = const [],
  });
  final List<List<Offset>> strokes;
  final int completed;
  final bool showGridModel, highlight;
  final Color color, muted, error;
  final List<Offset>? rejected;
  final double fraction;
  final List<int> marked;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide;
    final pen = Paint()
      ..strokeWidth = unit * .028
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    Path linePath(List<Offset> line) {
      final path = Path()..moveTo(line.first.dx * unit, line.first.dy * unit);
      for (final p in line.skip(1)) {
        path.lineTo(p.dx * unit, p.dy * unit);
      }
      return path;
    }

    for (var i = 0; i < completed; i++) {
      canvas.drawPath(
        linePath(strokes[i]),
        pen..color = marked.contains(i) ? error : color,
      );
    }
    if (showGridModel) {
      pen.color = muted.withValues(alpha: .18);
      for (final stroke in strokes.skip(completed)) {
        canvas.drawPath(linePath(stroke), pen);
      }
    }
    if (rejected case final line?) {
      final bad = Paint()
        ..color = error.withValues(alpha: .75)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = unit * .013
        ..style = PaintingStyle.stroke;
      if (line.length == 1) {
        canvas.drawCircle(
          line.first * unit,
          unit * .011,
          bad..style = PaintingStyle.fill,
        );
      } else {
        canvas.drawPath(linePath(line), bad);
      }
    }
    if (!highlight) return;
    final active = strokes[completed];
    final path = linePath(active);
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null) return;
    final distance = metric.length * fraction.clamp(0.0, 1.0);
    canvas.drawPath(
      metric.extractPath(0, distance),
      pen..color = color.withValues(alpha: .78),
    );
    final dot = Paint()..color = color;
    canvas.drawCircle(active.first * unit, unit * .022, dot);
    if (fraction < 1) {
      final tip = metric.getTangentForOffset(distance);
      if (tip != null) {
        canvas.drawCircle(
          tip.position,
          unit * .036,
          dot..color = color.withValues(alpha: .24),
        );
        canvas.drawCircle(tip.position, unit * .018, dot..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.strokes != strokes ||
      old.completed != completed ||
      old.highlight != highlight ||
      old.showGridModel != showGridModel ||
      old.color != color ||
      old.muted != muted ||
      old.error != error ||
      old.rejected != rejected ||
      old.fraction != fraction ||
      old.marked != marked;
}
