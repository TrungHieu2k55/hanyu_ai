part of 'online_writing.dart';

/// Write one character, pick it from the suggestions, then study it.
class _Predict extends StatefulWidget {
  const _Predict({required this.api, required this.soundEnabled});
  final LearnerApi api;
  final bool soundEnabled;

  @override
  State<_Predict> createState() => _PredictState();
}

class _PredictState extends State<_Predict> {
  /// Long enough to start the next stroke without interrupting it.
  static const _pause = Duration(milliseconds: 900);

  final strokes = <List<Offset>>[];
  Timer? timer;

  /// Changes with every edit, so an answer for older ink is dropped.
  int revision = 0;
  String operation = '';
  bool star = false, busy = false, noneMatch = false;
  Object? problem;
  Json? result, chosen;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void editInk(VoidCallback edit) {
    timer?.cancel();
    setState(() {
      edit();
      revision++;
      operation = const Uuid().v4();
      star = strokes.length == 1 && isStarGesture(strokes.single);
      busy = noneMatch = false;
      problem = result = chosen = null;
    });
  }

  void waitThenRecognize() {
    timer?.cancel();
    if (strokes.isEmpty || star) return;
    timer = Timer(_pause, recognize);
  }

  Future<void> recognize() async {
    final ink = revision;
    setState(() {
      busy = true;
      problem = null;
    });
    Json? answer;
    Object? failure;
    try {
      answer = await widget.api.upload(
        '/v1/handwriting/predict',
        operation,
        field: 'image',
        bytes: await encodeInk(strokes),
        mime: 'image/png',
        filename: 'handwriting.png',
      );
    } catch (error) {
      failure = error;
    }
    if (!mounted || ink != revision) return;
    setState(() {
      busy = false;
      result = answer;
      problem = failure;
    });
  }

  void choose(Json candidate) => setState(() => chosen = candidate);

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 416),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pad(context),
          const SizedBox(height: 12),
          if (star)
            _starNotice(context)
          else if (problem case final error?) ...[
            Semantics(liveRegion: true, child: Text(onlineError(error))),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: recognize,
              child: const Text('Nhận diện lại'),
            ),
          ] else if (busy)
            Semantics(
              liveRegion: true,
              child: const Text('Đang nhận diện…', textAlign: TextAlign.center),
            )
          else if (result case final prediction?)
            _answer(prediction)
          else
            Text(
              'Viết xong nhấc tay, app sẽ tự nhận diện.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.hanyu.muted),
            ),
        ],
      ),
    ),
  );

  Widget _answer(Json prediction) {
    final picked = chosen;
    if (picked != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChosenCharacter(
            key: ValueKey(picked['character_id']),
            api: widget.api,
            candidate: picked,
            soundEnabled: widget.soundEnabled,
          ),
          _ConfirmChoice(
            key: ValueKey(prediction['id']),
            api: widget.api,
            predictionId: prediction['id'] as String,
            characterId: picked['character_id'] as String,
          ),
          TextButton.icon(
            onPressed: () => setState(() => chosen = null),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Chọn chữ khác'),
          ),
        ],
      );
    }
    if (noneMatch) {
      return _NoMatch(
        api: widget.api,
        soundEnabled: widget.soundEnabled,
        onRewrite: () => editInk(strokes.clear),
        onBack: () => setState(() => noneMatch = false),
      );
    }
    return _Suggestions(
      prediction: prediction,
      onSelect: choose,
      onNone: () => setState(() => noneMatch = true),
    );
  }

  Widget _pad(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final style = TextButton.styleFrom(minimumSize: const Size(48, 48));
    return LearnerSurface(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Ô viết', style: typography.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Viết một chữ Hán ở giữa ô.',
            style: typography.bodyMedium?.copyWith(color: context.hanyu.muted),
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Ô viết chữ Hán',
            child: HandwritingPad(
              strokes: strokes,
              onStart: (point) => editInk(() => strokes.add([point])),
              onUpdate: (point) => setState(() => strokes.last.add(point)),
              onEnd: () {
                if (strokes.length == 1 && isStarGesture(strokes.single)) {
                  setState(() => star = true);
                }
                waitThenRecognize();
              },
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: strokes.isEmpty
                    ? null
                    : () {
                        editInk(strokes.removeLast);
                        waitThenRecognize();
                      },
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Hoàn tác'),
                style: style,
              ),
              TextButton.icon(
                onPressed: strokes.isEmpty
                    ? null
                    : () => editInk(strokes.clear),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Xóa bảng'),
                style: style,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _starNotice(BuildContext context) => Semantics(
    liveRegion: true,
    child: LearnerSurface(
      color: context.hanyu.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Hình này giống ngôi sao'),
          const SizedBox(height: 6),
          const Text(
            'Thử viết một chữ Hán, chẳng hạn 人 hoặc 大. Nhấc tay sau mỗi nét.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => editInk(strokes.clear),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Xóa và viết lại'),
          ),
        ],
      ),
    ),
  );
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({
    required this.prediction,
    required this.onSelect,
    required this.onNone,
  });
  final Json prediction;
  final ValueChanged<Json> onSelect;
  final VoidCallback onNone;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: colors.muted);
    final candidates = jsonRows(prediction, 'candidates');
    final others = candidates.skip(3).toList();
    return LearnerSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(liveRegion: true, child: const SectionTitle('Chữ gợi ý')),
          const SizedBox(height: 4),
          Text(
            prediction['uncertainty'] == 'low_confidence'
                ? 'Nét hơi khó đọc, gợi ý có thể chưa đúng.'
                : 'Chạm vào chữ giống chữ bạn vừa viết.',
            style: muted,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, candidate) in candidates.take(3).indexed) ...[
                if (index != 0) const SizedBox(width: 8),
                Expanded(
                  child: _Candidate(
                    candidate: candidate,
                    onPressed: () => onSelect(candidate),
                  ),
                ),
              ],
            ],
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Gợi ý khác', style: muted),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final candidate in others)
                  ActionChip(
                    label: Text(
                      candidate['hanzi'] as String,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    tooltip: 'Chọn ${candidate['hanzi']}',
                    onPressed: () => onSelect(candidate),
                  ),
              ],
            ),
          ],
          if (candidates.any((item) => item['meaning_source'] == 'cvdict')) ...[
            const SizedBox(height: 10),
            Text(
              'Nghĩa tham khảo từ từ điển CVDICT (CC BY-SA 4.0), '
              'đã rút gọn, có thể chưa chuẩn.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.muted),
            ),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: onNone,
            child: const Text('Không có chữ nào đúng'),
          ),
        ],
      ),
    );
  }
}

class _Candidate extends StatelessWidget {
  const _Candidate({required this.candidate, required this.onPressed});
  final Json candidate;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final hanzi = candidate['hanzi'] as String;
    final gloss = RecognitionGloss.fromResult(candidate);
    return Semantics(
      label: 'Chọn $hanzi, ${gloss.pinyin}, ${gloss.meaning}',
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 74),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          backgroundColor: colors.page,
          side: BorderSide(color: colors.control),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: ExcludeSemantics(
          child: _RecognitionText(hanzi: hanzi, gloss: gloss),
        ),
      ),
    );
  }
}

class _RecognitionText extends StatelessWidget {
  const _RecognitionText({required this.hanzi, required this.gloss});
  final String hanzi;
  final RecognitionGloss gloss;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          hanzi,
          style: theme.headlineMedium?.copyWith(color: colors.heading),
        ),
        if (gloss.pinyin.isNotEmpty)
          Text(
            gloss.pinyin,
            textAlign: TextAlign.center,
            style: theme.bodyMedium?.copyWith(
              color: colors.interactive,
              fontWeight: FontWeight.w600,
            ),
          ),
        Text(
          gloss.meaning,
          textAlign: TextAlign.center,
          style: theme.bodyMedium?.copyWith(
            color: colors.heading,
            height: 1.35,
          ),
        ),
        if (gloss.sample)
          Text(
            'Nghĩa mẫu',
            textAlign: TextAlign.center,
            style: theme.labelSmall?.copyWith(color: colors.muted),
          ),
      ],
    );
  }
}

/// Records the learner's first choice. The server keeps one per prediction.
class _ConfirmChoice extends StatefulWidget {
  const _ConfirmChoice({
    required this.api,
    required this.predictionId,
    required this.characterId,
    super.key,
  });
  final LearnerApi api;
  final String predictionId, characterId;

  @override
  State<_ConfirmChoice> createState() => _ConfirmChoiceState();
}

class _ConfirmChoiceState extends State<_ConfirmChoice> {
  final operation = const Uuid().v4();
  late final character = widget.characterId;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      await widget.api.write(
        '/v1/handwriting/predictions/${widget.predictionId}/confirm',
        operation,
        {'character_id': character},
      );
      if (mounted && failed) setState(() => failed = false);
    } on LearnerApiError catch (error) {
      // Another character was already recorded for this ink.
      if (error.code == 'INVALID_STATE') return;
      if (mounted) setState(() => failed = true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => failed
      ? Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              const Expanded(
                child: Text('Chưa ghi được lượt luyện này vào tiến độ.'),
              ),
              TextButton(onPressed: _save, child: const Text('Thử lại')),
            ],
          ),
        )
      : const SizedBox.shrink();
}

class _ChosenCharacter extends StatefulWidget {
  const _ChosenCharacter({
    required this.api,
    required this.candidate,
    required this.soundEnabled,
    super.key,
  });
  final LearnerApi api;
  final Json candidate;
  final bool soundEnabled;

  @override
  State<_ChosenCharacter> createState() => _ChosenCharacterState();
}

class _ChosenCharacterState extends State<_ChosenCharacter> {
  late final hanzi = widget.candidate['hanzi'] as String;
  late Future<Json> words = _find();
  late final Future<StrokeLibrary> library = StrokeLibrary.load(
    DefaultAssetBundle.of(context),
  );

  Future<Json> _find() =>
      widget.api.get('/v1/vocabulary', query: {'q': hanzi, 'limit': '10'});

  void _reload() {
    if (!mounted) return;
    setState(() {
      words = _find();
    });
  }

  @override
  Widget build(BuildContext context) {
    final gloss = RecognitionGloss.fromResult(widget.candidate);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WordHeading(
          hanzi: hanzi,
          pinyin: gloss.pinyin,
          meaning: gloss.meaning,
          action: PronunciationButton(
            hanzi: hanzi,
            soundEnabled: widget.soundEnabled,
            label: 'Nghe phát âm $hanzi',
            soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<StrokeLibrary>(
          future: library,
          builder: (context, snapshot) {
            final book = snapshot.data;
            if (book == null || !book.counts.containsKey(hanzi)) {
              return const SizedBox.shrink();
            }
            return LearnerTile(
              leading: const ToneIcon(
                Icons.draw_rounded,
                tone: HanyuTone.green,
              ),
              title: 'Luyện viết chữ này',
              subtitle: '${book.counts[hanzi]} nét',
              onTap: () => openOnlinePage(
                context,
                'Luyện viết $hanzi',
                _BundledGuide(
                  api: widget.api,
                  gloss: Future.value(gloss),
                  guide: book.guide(hanzi),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        const SectionTitle('Từ có chữ này'),
        const SizedBox(height: 6),
        OnlineData(future: words, retry: _reload, content: _words),
      ],
    );
  }

  Widget _words(Json data) {
    final found = [
      for (final word in jsonRows(data))
        if ((word['hanzi'] as String).contains(hanzi)) word,
    ];
    final own = found.where((word) => word['hanzi'] == hanzi).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (found.isEmpty)
          Text(
            'Kho từ chưa có từ nào chứa chữ này.',
            style: TextStyle(color: context.hanyu.muted),
          ),
        if (own != null && own['learning_item_id'] == null) ...[
          OnlineAction(
            label: 'Lưu $hanzi vào bộ ôn',
            intent: 'written:${own['entry_id']}',
            submit: (key) async {
              await widget.api.write('/v1/learning-items', key, {
                'source': {'kind': 'canonical', 'entry_id': own['entry_id']},
              });
              _reload();
            },
          ),
          const SizedBox(height: 6),
        ],
        for (final word in found)
          LearnerTile(
            title: '${word['hanzi']} · ${word['pinyin'] ?? ''}',
            subtitle: [
              ?word['vietnamese'] as String?,
              if (word['learning_item_id'] != null) 'Đã lưu vào bộ ôn',
            ].join('\n'),
            onTap: () => openOnlinePage(
              context,
              'Chi tiết từ',
              OnlineWordDetail(
                api: widget.api,
                id: word['entry_id'] as String,
                soundEnabled: widget.soundEnabled,
                onSavedChanged: (_) => _reload(),
              ),
            ),
          ),
      ],
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch({
    required this.api,
    required this.soundEnabled,
    required this.onRewrite,
    required this.onBack,
  });
  final LearnerApi api;
  final bool soundEnabled;
  final VoidCallback onRewrite, onBack;

  @override
  Widget build(BuildContext context) => LearnerSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Chưa tìm được chữ?'),
        const SizedBox(height: 6),
        const Text(
          'Viết to ở giữa ô, đủ nét và không nối các nét với nhau. '
          'Mỗi lần chỉ viết một chữ.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onRewrite,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Xóa và viết lại'),
        ),
        const SizedBox(height: 8),
        OnlineLink(
          leading: const ToneIcon(
            Icons.photo_camera_rounded,
            tone: HanyuTone.indigo,
          ),
          onlinePhotoWritingTitle,
          OnlineOcr(api: api, soundEnabled: soundEnabled),
        ),
        OnlineLink(
          leading: const ToneIcon(Icons.search_rounded),
          'Tìm bằng pinyin hoặc nghĩa',
          OnlineVocabulary(
            api: api,
            soundEnabled: soundEnabled,
            showHeading: false,
          ),
        ),
        TextButton(onPressed: onBack, child: const Text('Xem lại gợi ý')),
      ],
    ),
  );
}
