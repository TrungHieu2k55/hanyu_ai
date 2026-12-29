import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import 'admin_list.dart';

/// The server keeps at most this many examples for one word.
const maxWordExamples = 5;

final _notText = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// Two sentences that differ only in punctuation or spaces are the same one.
String exampleIdentity(Object? hanzi) =>
    (hanzi as String? ?? '').replaceAll(_notText, '').toLowerCase();

bool isBlankExample(Json example) => [
  'hanzi',
  'pinyin',
  'vietnamese',
].every((field) => (example[field] as String? ?? '').trim().isEmpty);

/// Asks for up to three new sentences. [avoid] holds sentences already seen.
Future<List<Json>> requestExamples(
  LearnerApi api, {
  required String entryId,
  required int level,
  required String key,
  Iterable<String> avoid = const [],
}) async {
  final seen = StringBuffer();
  for (final sentence in avoid) {
    // The API accepts 500 characters here.
    if (seen.length + sentence.length + 1 > 500) break;
    seen.writeln(sentence);
  }
  final response = await api.write('/v1/admin/vocabulary-coach', key, {
    'mode': 'example',
    'entry_ids': [entryId],
    'hsk_level': level,
    if (seen.isNotEmpty) 'text': seen.toString().trim(),
  });
  return [
    for (final example in jsonRows(response['output'] as Json, 'examples'))
      {
        ...example,
        'provenance': {
          'kind': 'ai',
          'provider': response['provider'],
          'model': response['model'],
          'request_key': key,
        },
      },
  ];
}

/// Adds the sentences that [shown] does not hold yet; returns how many.
int addNewExamples(List<Json> shown, List<Json> received) {
  final known = {for (final row in shown) exampleIdentity(row['hanzi'])};
  final fresh = [
    for (final row in received)
      if (known.add(exampleIdentity(row['hanzi']))) row,
  ];
  shown.addAll(fresh);
  return fresh.length;
}

/// One suggested sentence with its own checkbox, or the "Đã có" mark.
class ExampleSuggestionTile extends StatelessWidget {
  const ExampleSuggestionTile({
    required this.example,
    required this.word,
    required this.exists,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final Json example;
  final String word;
  final bool exists, selected;

  /// Null when this sentence cannot be chosen now.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hanzi = example['hanzi'] as String;
    final at = word.isEmpty ? -1 : hanzi.indexOf(word);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: 0.35)
            : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: CheckboxListTile(
          value: selected,
          onChanged: exists || onChanged == null
              ? null
              : (value) => onChanged!(value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.fromLTRB(8, 4, 12, 6),
          title: Text.rich(
            TextSpan(
              children: at < 0
                  ? [TextSpan(text: hanzi)]
                  : [
                      TextSpan(text: hanzi.substring(0, at)),
                      TextSpan(
                        text: word,
                        style: exists
                            ? null
                            : TextStyle(
                                color: colors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                      ),
                      TextSpan(text: hanzi.substring(at + word.length)),
                    ],
            ),
            style: theme.textTheme.titleMedium?.copyWith(
              fontFamily: 'Noto Sans SC',
              fontSize: 19,
              height: 1.4,
              color: exists ? colors.onSurfaceVariant : colors.onSurface,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                example['pinyin'] as String,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              Text(
                example['vietnamese'] as String,
                style: TextStyle(
                  color: exists ? colors.onSurfaceVariant : colors.onSurface,
                ),
              ),
              if (exists || at < 0) ...[
                const SizedBox(height: 6),
                AdminStatusChip(
                  status: exists ? 'no_change' : 'in_review',
                  label: exists ? 'Đã có' : 'Không thấy từ $word trong câu',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the editor pick sentences one by one. Pops with the chosen ones.
class ExampleSuggestionsDialog extends StatefulWidget {
  const ExampleSuggestionsDialog({
    required this.api,
    required this.entryId,
    required this.word,
    required this.level,
    required this.existing,
    required this.suggestions,
    super.key,
  });

  final LearnerApi api;
  final String entryId, word;
  final int level;
  final List<Json> existing;

  /// Owned by the caller, so reopening does not spend another AI request.
  final List<Json> suggestions;

  @override
  State<ExampleSuggestionsDialog> createState() =>
      _ExampleSuggestionsDialogState();
}

class _ExampleSuggestionsDialogState extends State<ExampleSuggestionsDialog> {
  final picked = <Json>{};
  late final known = {
    for (final row in widget.existing) exampleIdentity(row['hanzi']),
  };
  late final room = maxWordExamples - widget.existing.length;
  bool loading = false;
  String? message;
  String? requestKey;

  @override
  void initState() {
    super.initState();
    if (widget.suggestions.isEmpty) _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      message = null;
    });
    // A retry keeps its key, so a finished request is not paid for twice.
    final key = requestKey ??= const Uuid().v4();
    String? result;
    try {
      final received = await requestExamples(
        widget.api,
        entryId: widget.entryId,
        level: widget.level,
        key: key,
        avoid: [
          for (final row in [
            ...widget.suggestions.reversed,
            ...widget.existing,
          ])
            row['hanzi'] as String,
        ],
      );
      requestKey = null;
      if (addNewExamples(widget.suggestions, received) == 0) {
        result = 'AI chưa nghĩ ra câu mới. Thử lại sau nhé.';
      }
    } catch (error) {
      result = onlineError(error);
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      message = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final full = picked.length >= room;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text('AI gợi ý ví dụ cho ${widget.word}'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Đọc kỹ rồi chọn câu muốn thêm. Từ này có '
              '${widget.existing.length}/$maxWordExamples ví dụ, '
              'thêm được tối đa $room câu.',
              style: muted,
            ),
            const SizedBox(height: 16),
            for (final example in widget.suggestions)
              ExampleSuggestionTile(
                example: example,
                word: widget.word,
                exists: known.contains(exampleIdentity(example['hanzi'])),
                selected: picked.contains(example),
                onChanged: full && !picked.contains(example)
                    ? null
                    : (value) => setState(
                        () => value
                            ? picked.add(example)
                            : picked.remove(example),
                      ),
              ),
            if (loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  children: [
                    const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: const Text('AI đang soạn câu ví dụ…'),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              if (message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Semantics(liveRegion: true, child: Text(message!)),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: Text(
                    widget.suggestions.isEmpty ? 'Thử lại' : 'Gợi ý câu khác',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: picked.isEmpty
              ? null
              : () => Navigator.pop(context, [
                  for (final example in widget.suggestions)
                    if (picked.contains(example)) example,
                ]),
          child: Text(
            picked.isEmpty
                ? 'Chọn câu để thêm'
                : 'Thêm ${picked.length} câu vào bản nháp',
          ),
        ),
      ],
    );
  }
}
