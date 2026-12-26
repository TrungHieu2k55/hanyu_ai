import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';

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
  final proposals = <int, Json>{};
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
    if (existing.length >= 5) {
      throw const LearnerApiError(
        'INVALID_INPUT',
        'Đã đủ 5 ví dụ. Chỉnh trong mục từ trước.',
      );
    }
    if (!mounted) return;
    final key = requestKeys.putIfAbsent(index, () => const Uuid().v4());
    final response = await widget.api.write('/v1/admin/vocabulary-coach', key, {
      'mode': 'example',
      'entry_ids': [id],
      'hsk_level': widget.level,
    });
    final examples = jsonRows(response['output'] as Json, 'examples')
        .where(
          (e) =>
              (e['hanzi'] as String).contains(word['hanzi'] as String) &&
              !existing.any((row) => row['hanzi'] == e['hanzi']),
        )
        .toList();
    if (examples.isEmpty) {
      requestKeys.remove(index);
      throw const LearnerApiError(
        'INVALID_INPUT',
        'Chưa có ví dụ mới chứa từ này.',
      );
    }
    final example = examples.first;
    proposals[index] = {
      'expected_latest_revision': revision['revision'],
      'content': {
        ...content,
        'examples': [
          ...existing,
          {
            ...example,
            'provenance': {
              'kind': 'ai',
              'provider': response['provider'],
              'model': response['model'],
              'request_key': key,
            },
          },
        ],
      },
    };
  }

  Future<void> _process({required bool save}) async {
    if (active != null) return;
    if (save) {
      for (final i in chosen) {
        if (saved.contains(i) || proposals[i] == null) continue;
        final example = jsonRows(
          proposals[i]!['content'] as Json,
          'examples',
        ).last;
        if ([
              'hanzi',
              'pinyin',
              'vietnamese',
            ].any((key) => (example[key] as String).trim().isEmpty) ||
            !(example['hanzi'] as String).contains(
              widget.words[i]['hanzi'] as String,
            )) {
          setState(
            () => messages[i] = 'Điền đủ 3 trường và giữ từ gốc trong câu.',
          );
          return;
        }
      }
    }
    for (final index in chosen.toList()..sort()) {
      if (!mounted) return;
      if (saved.contains(index) || proposals.containsKey(index) != save) {
        continue;
      }
      setState(() {
        active = index;
        messages.remove(index);
      });
      try {
        if (save) {
          final request = proposals[index]!;
          await widget.api.write(
            "/v1/admin/vocabulary/${widget.words[index]['entry_id']}/revisions",
            saveKeys.putIfAbsent(index, () => const Uuid().v4()),
            request,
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
              'Chọn tối đa 5 từ. Mỗi từ dùng một lượt AI. Đọc lại ví dụ, bỏ chọn câu chưa phù hợp trước khi lưu. Bản nháp cần duyệt riêng.',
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
              if (proposals[index] case final Json body)
                _DraftSentence(
                  key: ValueKey(index),
                  body: body,
                  enabled: active == null && !saved.contains(index),
                  onEdited: () => saveKeys.remove(index),
                ),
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
              active == null && chosen.any((i) => !proposals.containsKey(i))
              ? () => _process(save: false)
              : null,
          child: const Text('Tạo ví dụ'),
        ),
        FilledButton(
          onPressed:
              active == null &&
                  chosen.any(
                    (i) => proposals.containsKey(i) && !saved.contains(i),
                  )
              ? () => _process(save: true)
              : null,
          child: const Text('Lưu nháp đã chọn'),
        ),
      ],
    ),
  );
}

class _DraftSentence extends StatelessWidget {
  const _DraftSentence({
    required this.body,
    required this.enabled,
    required this.onEdited,
    super.key,
  });
  final Json body;
  final bool enabled;
  final VoidCallback onEdited;
  @override
  Widget build(BuildContext context) {
    final example = (jsonRows(body['content'] as Json, 'examples')).last;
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
