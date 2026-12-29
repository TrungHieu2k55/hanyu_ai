import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import 'example_suggestions.dart';

/// Generate one request per approved word so a failed response never overwrites
/// another word's suggestion. Saving is a separate, explicit editorial action.
class LessonExampleDrafts extends StatefulWidget {
  const LessonExampleDrafts({
    required this.api,
    required this.words,
    required this.level,
    super.key,
  });

  final LearnerApi api;
  final List<Json> words;
  final int level;

  @override
  State<LessonExampleDrafts> createState() => _LessonExampleDraftsState();
}

class _LessonExampleDraftsState extends State<LessonExampleDrafts> {
  final chosen = <int>{};
  final drafts = <int, _WordDraft>{};
  final messages = <int, String>{};
  final saved = <int>{};
  final requestKeys = <int, String>{};
  final saveKeys = <int, String>{};
  int? active;

  Future<void> _generate(int index) async {
    final word = widget.words[index];
    final id = word['entry_id'];
    final latest = await widget.api.get('/v1/admin/vocabulary/$id');
    final revision = latest['latest'] as Json;
    if (latest['archived'] == true ||
        revision['id'] != word['revision_id'] ||
        revision['status'] != 'published') {
      throw const LearnerApiError(
        'STALE_VERSION',
        'Đã có thay đổi hoặc bản nháp khác. Kiểm tra mục từ trước.',
      );
    }
    final content = latest['content'] as Json;
    final existing = (content['examples'] as List? ?? const []).cast<Json>();
    if (existing.length >= maxWordExamples) {
      throw const LearnerApiError(
        'INVALID_INPUT',
        'Đã đủ 5 ví dụ. Chỉnh trong mục từ trước.',
      );
    }
    if (!mounted) return;
    final key = requestKeys.putIfAbsent(index, () => const Uuid().v4());
    final shown = drafts[index]?.suggestions ?? [];
    final received = await requestExamples(
      widget.api,
      entryId: id as String,
      level: widget.level,
      key: key,
      avoid: [
        for (final row in [...shown.reversed, ...existing])
          row['hanzi'] as String,
      ],
    );
    requestKeys.remove(index);
    addNewExamples(shown, received);
    final draft = drafts[index] = _WordDraft(
      revision: revision['revision'] as int,
      content: content,
      existing: existing,
      suggestions: shown,
    );
    if (!draft.hasNew) {
      throw const LearnerApiError(
        'INVALID_INPUT',
        'Các câu AI gợi ý đều đã có. Bấm “Tạo ví dụ” để xin câu khác.',
      );
    }
  }

  bool _needsIdeas(int index) => drafts[index]?.hasNew != true;

  bool _readyToSave(int index) =>
      !saved.contains(index) && (drafts[index]?.picked.isNotEmpty ?? false);

  Future<void> _process({required bool save}) async {
    if (active != null) return;
    if (save) {
      for (final i in chosen.where(_readyToSave)) {
        final problem = drafts[i]!.problem(widget.words[i]['hanzi'] as String);
        if (problem != null) {
          setState(() => messages[i] = problem);
          return;
        }
      }
    }
    for (final index in chosen.toList()..sort()) {
      if (!mounted) return;
      if (saved.contains(index) ||
          !(save ? _readyToSave(index) : _needsIdeas(index))) {
        continue;
      }
      setState(() {
        active = index;
        messages.remove(index);
      });
      try {
        if (save) {
          await widget.api.write(
            "/v1/admin/vocabulary/${widget.words[index]['entry_id']}/revisions",
            saveKeys.putIfAbsent(index, () => const Uuid().v4()),
            drafts[index]!.request,
          );
          saved.add(index);
        } else {
          await _generate(index);
        }
      } on FormatException {
        messages[index] = 'Phản hồi thiếu dữ liệu hợp lệ.';
      } on LearnerApiError catch (e) {
        messages[index] = e.message;
        if (e.code == 'QUOTA_EXCEEDED' ||
            e.code == 'FORBIDDEN' ||
            e.code == 'UNAUTHENTICATED') {
          break;
        }
      }
    }
    if (mounted) setState(() => active = null);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: active == null,
    child: AlertDialog(
      title: const Text('Soạn ví dụ theo nhóm'),
      scrollable: true,
      content: SizedBox(
        width: 580,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Chọn tối đa 5 từ rồi bấm “Tạo ví dụ”, mỗi từ dùng một lượt AI. Tích từng câu muốn giữ, sửa lại nếu cần rồi lưu nháp. Bản nháp cần duyệt riêng.',
            ),
            for (final (index, word) in widget.words.indexed) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: chosen.contains(index),
                onChanged:
                    active != null ||
                        saved.contains(index) ||
                        (chosen.length >= 5 && !chosen.contains(index))
                    ? null
                    : (value) => setState(() {
                        if (value == true) {
                          chosen.add(index);
                        } else {
                          chosen.remove(index);
                        }
                      }),
                title: Text("${word['hanzi']} · ${word['vietnamese']}"),
                subtitle: saved.contains(index)
                    ? const Text('Đã lưu nháp')
                    : messages[index] != null
                    ? Text(messages[index]!)
                    : null,
              ),
              if (active == index) const LinearProgressIndicator(),
              if (drafts[index] case final draft? when !saved.contains(index))
                for (final example in draft.suggestions) ...[
                  ExampleSuggestionTile(
                    example: example,
                    word: word['hanzi'] as String,
                    exists: draft.exists(example),
                    selected: draft.picked.contains(example),
                    onChanged:
                        active != null ||
                            (draft.full && !draft.picked.contains(example))
                        ? null
                        : (value) => setState(() {
                            if (value) {
                              draft.picked.add(example);
                            } else {
                              draft.picked.remove(example);
                            }
                            messages.remove(index);
                            saveKeys.remove(index);
                          }),
                  ),
                  if (draft.picked.contains(example))
                    _DraftSentence(
                      key: ObjectKey(example),
                      example: example,
                      enabled: active == null,
                      onEdited: () => saveKeys.remove(index),
                    ),
                ],
              const Divider(),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: active != null ? null : () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        OutlinedButton(
          onPressed:
              active == null &&
                  chosen.any((i) => !saved.contains(i) && _needsIdeas(i))
              ? () => _process(save: false)
              : null,
          child: const Text('Tạo ví dụ'),
        ),
        FilledButton(
          onPressed: active == null && chosen.any(_readyToSave)
              ? () => _process(save: true)
              : null,
          child: const Text('Lưu nháp đã chọn'),
        ),
      ],
    ),
  );
}

/// The suggestions for one word and the sentences picked from them.
class _WordDraft {
  _WordDraft({
    required this.revision,
    required this.content,
    required this.existing,
    required this.suggestions,
  });

  final int revision;
  final Json content;
  final List<Json> existing;
  final List<Json> suggestions;
  final picked = <Json>{};
  late final known = {
    for (final row in existing) exampleIdentity(row['hanzi']),
  };

  bool exists(Json example) =>
      known.contains(exampleIdentity(example['hanzi']));
  bool get hasNew => suggestions.any((row) => !exists(row));
  bool get full => existing.length + picked.length >= maxWordExamples;

  String? problem(String word) {
    final seen = {...known};
    for (final row in picked) {
      if ([
            'hanzi',
            'pinyin',
            'vietnamese',
          ].any((key) => (row[key] as String).trim().isEmpty) ||
          !(row['hanzi'] as String).contains(word)) {
        return 'Điền đủ 3 trường và giữ từ gốc trong câu.';
      }
      if (!seen.add(exampleIdentity(row['hanzi']))) {
        return 'Có câu trùng với ví dụ khác. Sửa hoặc bỏ chọn câu đó.';
      }
    }
    return null;
  }

  Json get request => {
    'expected_latest_revision': revision,
    'content': {
      ...content,
      'examples': [
        ...existing,
        for (final row in suggestions)
          if (picked.contains(row)) row,
      ],
    },
  };
}

class _DraftSentence extends StatelessWidget {
  const _DraftSentence({
    required this.example,
    required this.enabled,
    required this.onEdited,
    super.key,
  });
  final Json example;
  final bool enabled;
  final VoidCallback onEdited;
  @override
  Widget build(BuildContext context) {
    final source = example['provenance'] as Json;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text("AI · ${source['provider']} · ${source['model']}"),
        for (final (field, label) in [
          ('hanzi', 'Câu tiếng Trung'),
          ('pinyin', 'Pinyin'),
          ('vietnamese', 'Nghĩa Việt'),
        ])
          TextFormField(
            initialValue: example[field] as String,
            enabled: enabled,
            maxLines: null,
            maxLength: field == 'hanzi' ? 500 : 1000,
            decoration: InputDecoration(labelText: label),
            onChanged: (value) {
              example[field] = value.trim();
              onEdited();
            },
          ),
      ],
    );
  }
}
