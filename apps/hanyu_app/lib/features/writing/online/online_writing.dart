import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../../shared/handwriting_ink.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/handwriting_pad.dart';
import '../../../shared/widgets/writing_grid_painter.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../ocr/online/online_ocr.dart';
import '../../vocabulary/data/recognition_gloss.dart';
import '../../vocabulary/online/online_saved_words.dart';
import '../../vocabulary/online/online_vocabulary.dart';
import '../../../shared/online/online_widgets.dart';
import '../data/stroke_library.dart';
import '../domain/stroke_assessment.dart';
import '../domain/star_gesture.dart';

part 'stroke_practice.dart';
part 'writing_lookup.dart';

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
          const SectionTitle('Tra chữ Hán'),
          const SizedBox(height: 12),
          _WritingOption(
            title: 'Viết tay để tra chữ',
            description: 'Viết bằng ngón tay hoặc chuột để tìm một chữ Hán.',
            icon: const ToneIcon(Icons.gesture_rounded),
            page: _Predict(api: api, soundEnabled: soundEnabled),
          ),
          const SizedBox(height: 8),
          _WritingOption(
            title: onlinePhotoWritingTitle,
            description: 'Chụp hoặc chọn ảnh, rồi kiểm tra chữ đọc được.',
            icon: const ToneIcon(
              Icons.photo_camera_rounded,
              tone: HanyuTone.indigo,
            ),
            page: OnlineOcr(api: api, soundEnabled: soundEnabled),
          ),
          const SizedBox(height: 24),
          const SectionTitle('Luyện viết'),
          const SizedBox(height: 12),
          _WritingOption(
            title: 'Luyện theo thứ tự nét',
            description: 'Xem nét mẫu rồi viết theo từng nét.',
            icon: const ToneIcon(Icons.draw_rounded, tone: HanyuTone.green),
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
  final Widget icon;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    return LearnerTile(
      leading: icon,
      title: title,
      subtitle: description,
      onTap: () => openOnlinePage(context, title, page),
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
