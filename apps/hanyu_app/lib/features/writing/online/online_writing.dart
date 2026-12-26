import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../shared/handwriting_ink.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/handwriting_pad.dart';
import '../../../shared/widgets/writing_grid_painter.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../ocr/online/online_ocr.dart';
import '../../vocabulary/data/recognition_gloss.dart';
import '../../../shared/online/online_widgets.dart';
import '../data/stroke_library.dart';
import '../domain/stroke_assessment.dart';
import '../domain/star_gesture.dart';

part 'stroke_practice.dart';

class OnlineWriting extends StatelessWidget {
  const OnlineWriting({
    super.key,
    required this.api,
    this.soundEnabled = false,
  });
  final bool soundEnabled;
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
            page: OnlineOcr(api: api, soundEnabled: soundEnabled),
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
  bool star = false;
  int revision = 0;
  bool busy = false;
  Json? result;
  String? selectedId;

  void editInk(VoidCallback edit) => setState(() {
    edit();
    revision++;
    star = strokes.length == 1 && isStarGesture(strokes.single);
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
                      onEnd: () {
                        if (strokes.length == 1 &&
                            isStarGesture(strokes.single)) {
                          setState(() => star = true);
                        }
                      },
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
            if (star) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: LearnerSurface(
                  color: colors.soft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Hình này giống ngôi sao',
                        style: typography.titleMedium?.copyWith(
                          color: colors.heading,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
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
              ),
            ] else if (result == null) ...[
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
            _RecognitionText(
              hanzi: confirmed.first['hanzi'] as String,
              gloss: RecognitionGloss.fromResult(confirmed.first),
              emphasized: true,
            ),
          ],
          if (confirmedId == null && candidates.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, candidate) in candidates.indexed) ...[
                  if (index != 0) const SizedBox(width: 8),
                  Expanded(
                    child: _Candidate(
                      hanzi: candidate['hanzi'] as String,
                      gloss: RecognitionGloss.fromResult(candidate),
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
    required this.gloss,
    required this.selected,
    required this.onPressed,
  });

  final String hanzi;
  final RecognitionGloss gloss;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    return Semantics(
      label: 'Chọn $hanzi, ${gloss.pinyin}, ${gloss.meaning}',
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
          child: _RecognitionText(
            hanzi: hanzi,
            gloss: gloss,
            emphasized: selected,
          ),
        ),
      ),
    );
  }
}

class _RecognitionText extends StatelessWidget {
  const _RecognitionText({
    required this.hanzi,
    required this.gloss,
    this.emphasized = false,
  });
  final String hanzi;
  final RecognitionGloss gloss;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          hanzi,
          style: theme.headlineMedium?.copyWith(
            color: emphasized ? colors.interactive : colors.heading,
          ),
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

class _Characters extends StatefulWidget {
  const _Characters({required this.api});
  final LearnerApi api;
  @override
  State<_Characters> createState() => _CharactersState();
}

class _CharactersState extends State<_Characters> {
  static const _pageSize = 20;
  late final Future<StrokeLibrary> library = StrokeLibrary.load(
    DefaultAssetBundle.of(context),
  );
  late Future<Json> page = load();
  final search = TextEditingController();
  int offset = 0;
  String? cursor;
  String query = '';

  Future<Json> load() async {
    try {
      return await widget.api.get('/v1/characters', query: {'cursor': ?cursor});
    } on LearnerApiError catch (error) {
      if (!error.retryable) rethrow;
      return {'items': <Json>[], 'offline': true};
    }
  }

  void next(String? value) => setState(() {
    cursor = value;
    offset = 0;
    page = load();
  });

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<StrokeLibrary>(
    future: library,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      return OnlineData(
        future: page,
        retry: () => next(cursor),
        content: (data) => _catalog(context, snapshot.data, data),
      );
    },
  );

  Widget _catalog(BuildContext context, StrokeLibrary? book, Json data) {
    final colors = context.hanyu;
    final theme = Theme.of(context).textTheme;
    final remote = <String, Json>{
      for (final item in jsonRows(data))
        if (item['supports_strokes'] == true) item['hanzi'] as String: item,
    };
    final offline = data['offline'] == true;
    final searching = query.isNotEmpty;
    final characters = <String>{
      if (searching)
        for (final rune in query.runes) String.fromCharCode(rune)
      else
        for (final item in jsonRows(data)) item['hanzi'] as String,
    }..removeWhere((ch) => !remote.containsKey(ch) && book?.counts[ch] == null);
    final browseBook =
        !searching && (offline || (cursor == null && jsonRows(data).isEmpty));
    if (browseBook && book != null) {
      characters.addAll(book.counts.keys);
    }
    final words = characters.toList();
    final start = offset.clamp(0, words.length);
    final visible = words.skip(start).take(_pageSize);
    final remoteNext = data['next_cursor'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (book != null) ...[
          TextField(
            controller: search,
            decoration: InputDecoration(
              hintText: 'Nhập chữ Hán, ví dụ 你好',
              labelText: 'Tìm chữ để luyện',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa tìm kiếm',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        search.clear();
                        setState(() {
                          query = '';
                          offset = 0;
                        });
                      },
                    ),
            ),
            onChanged: (text) => setState(() {
              query = text.trim();
              offset = 0;
            }),
          ),
          const SizedBox(height: 12),
          if (!searching)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final ch in ['一', '人', '大', '中', '你', '好'])
                  if (book.counts.containsKey(ch))
                    ActionChip(
                      label: Text(ch, style: theme.titleLarge),
                      onPressed: () => _open(context, ch, remote[ch], book),
                    ),
              ],
            ),
          const SizedBox(height: 16),
        ],
        if (offline) ...[
          const Text(
            'Đang dùng mẫu trên máy. Kết quả chỉ hiện trong lượt luyện này.',
          ),
          TextButton(
            onPressed: () => next(null),
            child: const Text('Tải lại danh sách online'),
          ),
        ],
        if (book == null)
          const Text(
            'Chưa mở được bộ nét trên máy. Chỉ hiển thị mẫu đã công bố.',
          ),
        Text(
          searching
              ? 'Kết quả tìm kiếm'
              : browseBook
              ? 'Bộ chữ trên máy'
              : 'Chọn chữ để luyện',
          style: theme.titleLarge,
        ),
        const SizedBox(height: 10),
        if (words.isEmpty)
          Text(
            searching
                ? 'Chưa có mẫu cho chữ này. Thử một chữ Hán khác.'
                : 'Trang này chưa có mẫu phù hợp.',
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final columns =
                (constraints.maxWidth / (76 * scale.clamp(1.0, 2.0)))
                    .floor()
                    .clamp(1, 7);
            final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final ch in visible)
                  SizedBox(
                    width: width,
                    child: Material(
                      color: colors.surface,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: colors.border),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _open(context, ch, remote[ch], book),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 12,
                          ),
                          child: Column(
                            children: [
                              Text(
                                ch,
                                style: theme.headlineMedium?.copyWith(
                                  fontFamily: 'Noto Sans SC',
                                  color: colors.heading,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "${remote[ch]?['stroke_count'] ?? book?.counts[ch]} nét",
                                style: theme.labelMedium?.copyWith(
                                  color: colors.interactive,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              if (remote[ch] != null)
                                const Icon(
                                  Icons.cloud_done_outlined,
                                  size: 18,
                                  semanticLabel: 'Có lưu kết quả',
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          alignment: WrapAlignment.center,
          children: [
            if (offset > 0)
              TextButton(
                onPressed: () => setState(() => offset -= _pageSize),
                child: const Text('Trang trước'),
              )
            else if (!searching && cursor != null)
              TextButton(
                onPressed: () => next(null),
                child: const Text('Về trang đầu'),
              ),
            if (start + _pageSize < words.length)
              TextButton(
                onPressed: () => setState(() => offset += _pageSize),
                child: const Text('Trang tiếp'),
              )
            else if (!searching && remoteNext != null)
              TextButton(
                onPressed: () => next(remoteNext),
                child: const Text('Trang tiếp'),
              ),
          ],
        ),
        if (book != null) ...[
          const SizedBox(height: 12),
          Text(
            'Hanzi Writer Data · Make Me a Hanzi\n'
            '© 1999 Arphic Technology Co., Ltd. Được phép phân phối lại theo giấy phép Arphic. Dữ liệu không kèm bảo hành.',
            style: theme.bodySmall,
            textAlign: TextAlign.center,
          ),
          TextButton.icon(
            icon: const Icon(Icons.info_outline, size: 18),
            label: const Text('Nguồn nét mẫu và giấy phép'),
            onPressed: () => openOnlinePage(
              context,
              'Giấy phép dữ liệu nét',
              FutureBuilder<String>(
                future: StrokeLibrary.license(DefaultAssetBundle.of(context)),
                builder: (context, license) => SelectableText(
                  license.hasError
                      ? 'Chưa đọc được giấy phép.'
                      : license.data ?? 'Đang tải giấy phép…',
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _open(
    BuildContext context,
    String ch,
    Json? published,
    StrokeLibrary? book,
  ) {
    FocusScope.of(context).unfocus();
    final gloss = _lookupCharacter(widget.api, ch);
    openOnlinePage(
      context,
      'Luyện viết $ch',
      published != null
          ? _StrokeAsset(
              api: widget.api,
              gloss: gloss,
              id: published['id'] as String,
            )
          : _BundledGuide(
              api: widget.api,
              gloss: gloss,
              guide: book!.guide(ch),
            ),
    );
  }
}

// Never block the writing pad on a network lookup. A word containing the
// character may have a different meaning, so accept exact matches only.
Future<RecognitionGloss> _lookupCharacter(LearnerApi api, String ch) async {
  final local = RecognitionGloss.fromResult({'hanzi': ch});
  if (local.sample) return local;
  try {
    final data = await api.get(
      '/v1/vocabulary',
      query: {'q': ch, 'limit': '20'},
    );
    for (final word in jsonRows(data)) {
      if (word['hanzi'] == ch &&
          word['vietnamese'] is String &&
          (word['vietnamese'] as String).trim().isNotEmpty) {
        return RecognitionGloss.fromResult(word);
      }
    }
  } on LearnerApiError {
    return local;
  }
  return local;
}

class _BundledGuide extends StatelessWidget {
  final Future<RecognitionGloss> gloss;
  const _BundledGuide({
    required this.api,
    required this.gloss,
    required this.guide,
  });
  final LearnerApi api;
  final Future<List<List<Offset>>> guide;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<List<Offset>>>(
    future: guide,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text('Chưa mở được mẫu. Quay lại và chọn chữ khác.');
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return _StrokeQuiz(
        api: api,
        gloss: gloss,
        revision: null,
        guide: snapshot.requireData,
      );
    },
  );
}

class _StrokeAsset extends StatelessWidget {
  final Future<RecognitionGloss> gloss;
  const _StrokeAsset({
    required this.api,
    required this.gloss,
    required this.id,
  });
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
    final List<List<Offset>> medians;
    try {
      medians = StrokeLibrary.normalizeMedians(
        data['medians'],
        data['stroke_count'] as int,
      );
    } on FormatException {
      return const Text('Dữ liệu nét chưa đúng định dạng.');
    }
    return _StrokeQuiz(
      api: api,
      gloss: gloss,
      revision: data['revision_id'] as String,
      guide: medians,
    );
  });
}
