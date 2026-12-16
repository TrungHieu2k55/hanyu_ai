import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../shared/handwriting_ink.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/handwriting_pad.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../ocr/online/online_ocr.dart';
import '../../../shared/online/online_widgets.dart';
import '../domain/stroke_assessment.dart';

class OnlineWriting extends StatelessWidget {
  const OnlineWriting({super.key, required this.api});
  final LearnerApi api;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Tra chữ Hán', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _WritingOption(
            title: 'Viết tay để tra chữ',
            description: 'Viết bằng ngón tay hoặc chuột để tìm một chữ Hán.',
            icon: FigmaGlyph.navPractice,
            page: _Predict(api: api),
          ),
          const SizedBox(height: 8),
          _WritingOption(
            title: onlinePhotoWritingTitle,
            description: 'Chụp hoặc chọn ảnh, rồi kiểm tra chữ đọc được.',
            icon: FigmaGlyph.cameraOutline,
            page: OnlineOcr(api: api),
          ),
          const SizedBox(height: 24),
          Text('Luyện viết', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _WritingOption(
            title: 'Luyện theo thứ tự nét',
            description: 'Xem nét mẫu rồi viết theo từng nét.',
            icon: FigmaGlyph.navPractice,
            page: _Characters(api: api),
          ),
        ],
      ),
    ),
  );
}

class _WritingOption extends StatelessWidget {
  const _WritingOption({
    required this.title,
    required this.description,
    required this.icon,
    required this.page,
  });

  final String title, description;
  final FigmaGlyph icon;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final typography = Theme.of(context).textTheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openOnlinePage(context, title, page),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: FigmaIcon(icon, color: colors.interactive),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: typography.titleMedium?.copyWith(
                        color: colors.heading,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: typography.bodyMedium?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: colors.muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _Predict extends StatefulWidget {
  const _Predict({required this.api});
  final LearnerApi api;

  @override
  State<_Predict> createState() => _PredictState();
}

class _PredictState extends State<_Predict> {
  final strokes = <List<Offset>>[];
  int revision = 0;
  bool busy = false;
  Json? result;
  String? selectedId;

  void editInk(VoidCallback edit) => setState(() {
    edit();
    revision++;
    result = null;
    selectedId = null;
  });

  Future<void> submit(Future<Json> Function() request) async {
    setState(() => busy = true);
    try {
      final data = await request();
      if (mounted) setState(() => result = data);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final typography = Theme.of(context).textTheme;
    final canEdit = !busy && strokes.isNotEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 416),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LearnerSurface(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Ô viết', style: typography.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Viết một chữ Hán ở giữa ô.',
                    style: typography.bodyMedium?.copyWith(color: colors.muted),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    label: 'Ô viết chữ Hán',
                    child: HandwritingPad(
                      strokes: strokes,
                      enabled: !busy,
                      onStart: (point) => editInk(() => strokes.add([point])),
                      onUpdate: (point) =>
                          setState(() => strokes.last.add(point)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: canEdit
                            ? () => editInk(strokes.removeLast)
                            : null,
                        icon: const Icon(Icons.undo, size: 18),
                        label: const Text('Hoàn tác'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: canEdit
                            ? () => editInk(strokes.clear)
                            : null,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Xóa bảng'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (result == null) ...[
              const SizedBox(height: 12),
              OnlineAction(
                label: 'Nhận diện chữ',
                busyLabel: 'Đang nhận diện…',
                readableBusyLabel: true,
                intent: 'predict:$revision',
                enabled: canEdit,
                submit: (key) => submit(() async {
                  final png = await encodeInk(strokes);
                  return widget.api.upload(
                    '/v1/handwriting/predict',
                    key,
                    field: 'image',
                    bytes: png,
                    mime: 'image/png',
                    filename: 'handwriting.png',
                  );
                }),
              ),
            ],
            if (result case final Json prediction) ...[
              const SizedBox(height: 16),
              _PredictionResult(
                prediction: prediction,
                selectedId: selectedId,
                onSelect: busy ? null : (id) => setState(() => selectedId = id),
                confirm: (id, key) => submit(
                  () => widget.api.write(
                    '/v1/handwriting/predictions/${prediction['id']}/confirm',
                    key,
                    {'character_id': id},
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

class _PredictionResult extends StatelessWidget {
  const _PredictionResult({
    required this.prediction,
    required this.selectedId,
    required this.onSelect,
    required this.confirm,
  });

  final Json prediction;
  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final Future<void> Function(String id, String key) confirm;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final typography = Theme.of(context).textTheme;
    final candidates = jsonRows(prediction, 'candidates');
    final confirmedId = prediction['confirmed_character_id'];
    final confirmed = candidates.where(
      (row) => row['character_id'] == confirmedId,
    );
    final message = switch ((confirmedId != null, candidates.isEmpty)) {
      (true, _) => 'Đã xác nhận chữ.',
      (_, true) => 'Chưa có gợi ý. Hãy viết lại chữ trong ô.',
      _ when prediction['uncertainty'] != 'normal' =>
        'Gợi ý chưa chắc chắn. Kiểm tra chữ trước khi chọn.',
      _ => 'Chọn chữ giống với chữ bạn vừa viết.',
    };
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              confirmedId == null ? 'Chữ gợi ý' : 'Kết quả nhận diện',
              style: typography.titleLarge?.copyWith(color: colors.heading),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: typography.bodyMedium?.copyWith(color: colors.muted),
          ),
          if (confirmed.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '${confirmed.first['hanzi']}',
              style: typography.headlineLarge?.copyWith(
                color: colors.interactive,
              ),
            ),
          ],
          if (confirmedId == null && candidates.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (index, candidate) in candidates.indexed) ...[
                  if (index != 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Candidate(
                      hanzi: candidate['hanzi'] as String,
                      selected: selectedId == candidate['character_id'],
                      onPressed: onSelect == null
                          ? null
                          : () =>
                                onSelect!(candidate['character_id'] as String),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            OnlineAction(
              label: 'Xác nhận chữ',
              intent: 'confirm:${prediction['id']}:$selectedId',
              enabled: onSelect != null && selectedId != null,
              submit: (key) => confirm(selectedId!, key),
            ),
          ],
        ],
      ),
    );
  }
}

class _Candidate extends StatelessWidget {
  const _Candidate({
    required this.hanzi,
    required this.selected,
    required this.onPressed,
  });

  final String hanzi;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    return Semantics(
      label: 'Chọn $hanzi',
      selected: selected,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 74),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          backgroundColor: selected ? colors.soft : colors.page,
          side: BorderSide(
            color: selected ? colors.interactive : colors.control,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: ExcludeSemantics(
          child: Text(
            hanzi,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: selected ? colors.interactive : colors.heading,
            ),
          ),
        ),
      ),
    );
  }
}

class _Characters extends StatefulWidget {
  const _Characters({required this.api});
  final LearnerApi api;
  @override
  State<_Characters> createState() => _CharactersState();
}

class _CharactersState extends State<_Characters> {
  String? cursor;
  late Future<Json> page = load();
  Future<Json> load() =>
      widget.api.get('/v1/characters', query: {'cursor': ?cursor});
  void next(String? value) => setState(() {
    cursor = value;
    page = load();
  });

  @override
  Widget build(BuildContext context) => OnlineData(
    future: page,
    retry: () => next(cursor),
    content: (data) => Column(
      children: [
        if (jsonRows(data).isEmpty) const Text('Chưa có chữ được công bố.'),
        for (final character in jsonRows(data))
          ListTile(
            enabled: character['supports_strokes'] == true,
            title: Text(character['hanzi'] as String),
            subtitle: Text(
              character['supports_strokes'] == true
                  ? "${character['stroke_count']} nét"
                  : 'Chưa có dữ liệu nét',
            ),
            onTap: character['supports_strokes'] != true
                ? null
                : () => openOnlinePage(
                    context,
                    'Luyện viết ${character['hanzi']}',
                    _StrokeAsset(
                      api: widget.api,
                      id: character['id'] as String,
                    ),
                  ),
          ),
        if (cursor != null)
          TextButton(
            onPressed: () => next(null),
            child: const Text('Về trang đầu'),
          ),
        if (data['next_cursor'] case final String value)
          TextButton(
            onPressed: () => next(value),
            child: const Text('Trang tiếp'),
          ),
      ],
    ),
  );
}

class _StrokeAsset extends StatelessWidget {
  const _StrokeAsset({required this.api, required this.id});
  final LearnerApi api;
  final String id;

  Future<Json> _load() async {
    final asset = await api.get('/v1/characters/$id/strokes');
    final url = Uri.parse(asset['asset_url'] as String);
    if (url.scheme != 'https') {
      throw const LearnerApiError(
        'INVALID_ASSET',
        'Liên kết nét viết không hợp lệ.',
      );
    }
    final response = await http.get(url).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 2 * 1024 * 1024) {
      throw const LearnerApiError(
        'ASSET_UNAVAILABLE',
        'Chưa tải được dữ liệu nét.',
      );
    }
    final Json content = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
    final medians = content['medians'] as List?;
    if (medians == null ||
        medians.isEmpty ||
        medians.length != asset['stroke_count']) {
      throw const LearnerApiError(
        'INVALID_ASSET',
        'Dữ liệu nét chưa đúng định dạng.',
      );
    }
    return {...asset, 'medians': medians};
  }

  @override
  Widget build(BuildContext context) => OnlineResource(_load, (data, _) {
    final medians = (data['medians'] as List)
        .map(
          (line) => (line as List)
              .map(
                (pair) => Offset(
                  ((pair as List)[0] as num).toDouble() / 1024,
                  (900 - (pair[1] as num).toDouble()) / 1024,
                ),
              )
              .toList(),
        )
        .toList();
    if (medians.any((line) => line.length < 2)) {
      return const Text('Dữ liệu nét chưa đủ điểm.');
    }
    return _StrokeQuiz(
      api: api,
      revision: data['revision_id'] as String,
      guide: medians,
    );
  });
}

class _StrokeQuiz extends StatefulWidget {
  const _StrokeQuiz({
    required this.api,
    required this.revision,
    required this.guide,
  });
  final LearnerApi api;
  final String revision;
  final List<List<Offset>> guide;
  @override
  State<_StrokeQuiz> createState() => _StrokeQuizState();
}

class _StrokeQuizState extends State<_StrokeQuiz> {
  final drawn = <List<Offset>>[];
  final time = Stopwatch()..start();
  int completed = 0;
  int mistakes = 0;
  int hints = 0;
  int? finishedAt;
  bool hint = false;
  String? feedback;
  Json? result;
  int attempt = 0;

  void check() {
    final assessment = assessStroke(drawn.last, widget.guide[completed]);
    final message = switch (assessment) {
      StrokeFeedback.accepted => 'Nét đúng. Viết tiếp nét kế tiếp.',
      StrokeFeedback.tooShort => 'Nét quá ngắn. Kéo bút hết đường nét mẫu.',
      StrokeFeedback.start => 'Mở nét mẫu để xem chấm đánh dấu điểm bắt đầu.',
      StrokeFeedback.end => 'Kết thúc ở điểm cuối của nét mẫu.',
      StrokeFeedback.direction =>
        'Bạn viết ngược chiều. Mở nét mẫu để xem điểm bắt đầu.',
      StrokeFeedback.shape =>
        'Đường bút lệch nét mẫu. Thử đi chậm qua chỗ cong hoặc gấp.',
    };
    setState(() {
      if (assessment == StrokeFeedback.accepted) {
        completed++;
        hint = false;
      } else {
        mistakes++;
        drawn.removeLast();
      }
      feedback = message;
      if (completed == widget.guide.length) {
        finishedAt = time.elapsedMilliseconds;
        feedback = 'Đã hoàn thành tất cả nét.';
      }
    });
  }

  void restart() => setState(() {
    drawn.clear();
    completed = mistakes = hints = 0;
    attempt++;
    finishedAt = null;
    feedback = null;
    hint = false;
    result = null;
    time.reset();
    time.start();
  });

  @override
  Widget build(BuildContext context) {
    final done = completed == widget.guide.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Đã hoàn thành $completed/${widget.guide.length} nét · $mistakes lỗi · $hints lần mở mẫu',
        ),
        HandwritingPad(
          strokes: drawn,
          enabled: !done,
          overlay: hint && !done
              ? _GuidePainter(widget.guide[completed])
              : null,
          onStart: (point) => setState(() => drawn.add([point])),
          onUpdate: (point) => setState(() => drawn.last.add(point)),
          onEnd: check,
        ),
        if (feedback case final String message)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(liveRegion: true, child: Text(message)),
          ),
        if (!done)
          OutlinedButton(
            onPressed: hint
                ? null
                : () => setState(() {
                    hint = true;
                    hints++;
                  }),
            child: const Text('Hiện nét mẫu'),
          )
        else if (result == null)
          OnlineAction(
            label: 'Lưu kết quả luyện nét',
            intent: 'quiz:${widget.revision}:$attempt:$finishedAt',
            submit: (key) async {
              final saved = await widget.api.write(
                '/v1/handwriting/quiz-attempts',
                key,
                {
                  'character_revision_id': widget.revision,
                  'completed_strokes': completed,
                  'mistakes': mistakes,
                  'hints': hints,
                  'duration_ms': finishedAt,
                },
              );
              if (mounted) setState(() => result = saved);
            },
          )
        else ...[
          LearnerSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Điểm luyện nét ${result!['score']}/100',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text('Điểm dựa trên số lỗi và số lần mở nét mẫu.'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: restart, child: const Text('Luyện lại')),
        ],
      ],
    );
  }
}

class _GuidePainter extends CustomPainter {
  const _GuidePainter(this.points);
  final List<Offset> points;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = Colors.teal.withValues(alpha: .4)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    Offset place(Offset point) =>
        Offset(point.dx * size.width, point.dy * size.height);
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(place(points[i - 1]), place(points[i]), pen);
    }
    canvas.drawCircle(place(points.first), 7, pen);
  }

  @override
  bool shouldRepaint(_GuidePainter oldDelegate) => oldDelegate.points != points;
}
