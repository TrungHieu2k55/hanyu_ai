import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/widgets/status_panel.dart';

import 'online_saved_words.dart';

class OnlineVocabulary extends StatefulWidget {
  const OnlineVocabulary({
    super.key,
    required this.api,
    required this.soundEnabled,
    this.onReviewChanged,
    this.showHeading = true,
    this.sideColumn = false,
  });

  final LearnerApi api;
  final bool soundEnabled;
  final VoidCallback? onReviewChanged;
  final bool showHeading;

  /// Beside another page's content, so the heading is a section heading.
  final bool sideColumn;

  @override
  State<OnlineVocabulary> createState() => _OnlineVocabularyState();
}

class _OnlineVocabularyState extends State<OnlineVocabulary> {
  final search = TextEditingController();
  final saved = <String, bool>{};
  final additionalWords = <String, Json>{};
  String query = '';
  int? level;
  int searchVersion = 0;
  String? nextCursor;
  String? moreError;
  bool loadingMore = false;
  bool fetchedMore = false;
  Timer? debounce;
  (String, bool) observedInput = ('', false);
  late Future<Json> firstPage;

  @override
  void initState() {
    super.initState();
    firstPage = _fetch();
    search.addListener(_inputChanged);
  }

  Future<Json> _fetch({String? cursor}) => widget.api.get(
    '/v1/vocabulary',
    query: {
      'limit': '20',
      if (query.isNotEmpty) 'q': query,
      if (level != null) 'hsk_level': '$level',
      'cursor': ?cursor,
    },
  );

  void _search(int? selectedLevel, {bool force = false}) {
    debounce?.cancel();
    final submitted = search.text.trim();
    if (!force && submitted == query && selectedLevel == level) return;
    setState(() {
      query = submitted;
      level = selectedLevel;
      searchVersion++;
      additionalWords.clear();
      saved.clear();
      nextCursor = null;
      fetchedMore = false;
      loadingMore = false;
      moreError = null;
      firstPage = _fetch();
    });
  }

  void _inputChanged() {
    final composing = search.value.composing;
    final isComposing = composing.isValid && !composing.isCollapsed;
    final changed = (search.text, isComposing);
    if (changed == observedInput) return;
    observedInput = changed;
    setState(() {});
    debounce?.cancel();
    if (isComposing) return;
    debounce = Timer(const Duration(milliseconds: 350), () => _search(level));
  }

  void _clear() {
    search.clear();
    _search(level, force: true);
  }

  Future<void> _loadMore(String cursor) async {
    if (loadingMore) return;
    final version = searchVersion;
    setState(() {
      loadingMore = true;
      moreError = null;
    });
    try {
      final result = await _fetch(cursor: cursor);
      if (!mounted || searchVersion != version) return;
      setState(() {
        for (final word in jsonRows(result)) {
          additionalWords[word['entry_id'] as String] = word;
        }
        fetchedMore = true;
        nextCursor = result['next_cursor'] as String?;
      });
    } catch (error) {
      if (mounted && searchVersion == version) {
        setState(() => moreError = onlineError(error));
      }
    } finally {
      if (mounted && searchVersion == version) {
        setState(() => loadingMore = false);
      }
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.showHeading) ...[
        Text(
          'Tra từ điển',
          style: widget.sideColumn
              ? Theme.of(context).textTheme.titleLarge
              : Theme.of(context).textTheme.headlineMedium,
        ),
        SizedBox(height: widget.sideColumn ? 12 : 16),
      ],
      TextField(
        controller: search,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: 'Tìm từ vựng',
          helperText: 'Hán tự, Pinyin hoặc nghĩa Việt',
          helperMaxLines: 2,
          prefixIcon: IconButton(
            tooltip: 'Tìm từ',
            icon: const Icon(Icons.search),
            onPressed: () {
              FocusManager.instance.primaryFocus?.unfocus();
              _search(level);
            },
          ),
          suffixIcon: search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Xóa từ khóa',
                  icon: const Icon(Icons.clear),
                  onPressed: _clear,
                ),
        ),
        onSubmitted: (_) => _search(level),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final value in [null, 1, 2, 3, 4, 5, 6])
            ChoiceChip(
              label: Text(value == null ? 'Tất cả' : 'HSK $value'),
              selected: level == value,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) {
                FocusManager.instance.primaryFocus?.unfocus();
                _search(value);
              },
            ),
        ],
      ),
      const SizedBox(height: 8),
      OnlineLink(
        leading: const ToneIcon(Icons.bookmark_rounded),
        'Từ đã lưu và từ riêng',
        OnlineSavedWords(api: widget.api, onSavedChanged: _markSaved),
      ),
      const SizedBox(height: 16),
      OnlineData(
        future: firstPage,
        retry: () => _search(level, force: true),
        content: _results,
      ),
    ],
  );

  Widget _results(Json data) {
    final words = {
      for (final word in jsonRows(data)) word['entry_id'] as String: word,
      ...additionalWords,
    };
    final cursor = fetchedMore ? nextCursor : data['next_cursor'] as String?;
    if (words.isEmpty) {
      return StatusPanel(
        icon: Icons.search_off_outlined,
        title: query.isEmpty && level == null
            ? 'Chưa có từ vựng'
            : 'Không có kết quả',
        message: level != null
            ? 'Chưa thấy từ phù hợp ở HSK $level. Thử tìm ở tất cả cấp.'
            : query.isNotEmpty
            ? 'Thử cách viết khác, Pinyin hoặc nghĩa tiếng Việt.'
            : 'Chưa có từ vựng được công bố.',
        actionLabel: level != null ? 'Bỏ lọc cấp' : 'Xóa từ khóa',
        onAction: level != null
            ? () => _search(null)
            : query.isNotEmpty
            ? _clear
            : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text('Đang hiển thị ${words.length} từ'),
        ),
        const SizedBox(height: 8),
        for (final entry in words.entries) ...[
          _wordCard(entry.key, entry.value),
          const SizedBox(height: 12),
        ],
        if (moreError case final String message)
          Semantics(liveRegion: true, child: Text(message)),
        if (cursor != null)
          OutlinedButton(
            onPressed: loadingMore ? null : () => _loadMore(cursor),
            child: Text(
              loadingMore
                  ? 'Đang tải thêm…'
                  : moreError == null
                  ? 'Tải thêm từ'
                  : 'Thử tải thêm',
            ),
          ),
      ],
    );
  }

  Widget _wordCard(String id, Json word) {
    final type = Theme.of(context).textTheme;
    final colors = context.hanyu;
    final hanzi = word['hanzi'] as String;
    return LearnerSurface(
      key: ValueKey(id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hanzi, style: type.headlineMedium),
                    Text(
                      word['pinyin'] as String? ?? '',
                      style: type.titleSmall?.copyWith(
                        color: colors.interactive,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      word['vietnamese'] as String? ?? '',
                      style: type.bodyLarge,
                    ),
                    if (word['hsk_level'] case final int wordLevel)
                      Text(
                        'HSK $wordLevel',
                        style: type.bodyMedium?.copyWith(color: colors.muted),
                      ),
                  ],
                ),
              ),
              PronunciationButton(
                hanzi: hanzi,
                soundEnabled: widget.soundEnabled,
                soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (saved[id] ?? word['learning_item_id'] != null)
            Row(
              children: [
                Icon(Icons.check_circle, size: 20, color: colors.success),
                const SizedBox(width: 8),
                const Expanded(child: Text('Đã lưu vào bộ ôn')),
              ],
            )
          else
            OnlineAction(
              label: 'Lưu vào bộ ôn',
              secondary: true,
              intent: 'save:$id',
              submit: (key) async {
                await widget.api.write('/v1/learning-items', key, {
                  'source': {'kind': 'canonical', 'entry_id': id},
                });
                _markSaved(id, true);
              },
            ),
          TextButton(
            onPressed: () => openOnlinePage(
              context,
              'Chi tiết từ',
              OnlineWordDetail(
                api: widget.api,
                id: id,
                soundEnabled: widget.soundEnabled,
                onSavedChanged: (active) => _markSaved(id, active),
              ),
            ),
            child: const Text('Xem mục từ'),
          ),
        ],
      ),
    );
  }

  void _markSaved(String id, bool active) {
    if (!mounted) return;
    setState(() => saved[id] = active);
    widget.onReviewChanged?.call();
  }
}
