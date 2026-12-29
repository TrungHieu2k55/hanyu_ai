import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/online/learning_illustration.dart';
import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/ui_tokens.dart';
import '../../../shared/widgets/learner_surface.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../profile/online/online_feedback.dart';

class OnlineWordDetail extends StatelessWidget {
  const OnlineWordDetail({
    super.key,
    required this.api,
    required this.id,
    required this.soundEnabled,
    this.onSavedChanged,
  });
  final LearnerApi api;
  final String id;
  final bool soundEnabled;
  final ValueChanged<bool>? onSavedChanged;
  @override
  Widget build(BuildContext context) => OnlineResource(
    () async {
      final word = await api.get('/v1/vocabulary/$id');
      try {
        await api.change('POST', '/v1/study/lookups/$id', const Uuid().v4());
      } on LearnerApiError {
        // Dictionary content remains readable if history recording fails.
      }
      return word;
    },
    (word, reload) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WordHeading(
          hanzi: word['hanzi'] as String,
          pinyin: word['pinyin'] as String? ?? '',
          meaning: word['vietnamese'] as String? ?? '',
          action: soundEnabled
              ? null
              : PronunciationButton(
                  hanzi: word['hanzi'] as String,
                  soundEnabled: false,
                  label: 'Nghe phát âm',
                  soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
                ),
        ),
        const SizedBox(height: 14),
        if (word['illustration'] case final Json image) ...[
          const SizedBox(height: 12),
          LearningIllustration(api: api, image: image),
          const SizedBox(height: 12),
        ],
        if (soundEnabled)
          OnlineAudio(
            label: 'Nghe phát âm',
            load: (key) async =>
                (await api.write('/v1/tts', key, {
                      'kind': 'vocabulary',
                      'revision_id': word['revision_id'],
                    }))['url']
                    as String,
          ),
        if (jsonRows(word, 'examples') case final examples
            when examples.isNotEmpty) ...[
          const SizedBox(height: 20),
          LearnerGroup(
            title: 'Câu ví dụ',
            children: [
              for (final sentence in examples)
                ListTile(
                  title: Text("${sentence['hanzi']} · ${sentence['pinyin']}"),
                  subtitle: Text(sentence['vietnamese'] as String),
                  trailing: (sentence['hanzi'] as String).trim().isEmpty
                      ? null
                      : PronunciationButton(
                          hanzi: sentence['hanzi'] as String,
                          soundEnabled: soundEnabled,
                          label: 'Nghe câu ví dụ',
                          soundSettingsLabel: 'Sửa hồ sơ và âm thanh',
                        ),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ] else
          const SizedBox(height: 12),
        if (word['learning_item_id'] case final String saved)
          OnlineLink(
            leading: const ToneIcon(Icons.bookmark_rounded),
            'Mở trong bộ ôn',
            OnlineLearningItem(
              api: api,
              id: saved,
              onStatusChanged: (active) {
                onSavedChanged?.call(active);
                reload();
              },
            ),
          )
        else
          OnlineAction(
            label: 'Lưu vào bộ ôn',
            intent: 'word:$id',
            submit: (key) async {
              await api.write('/v1/learning-items', key, {
                'source': {'kind': 'canonical', 'entry_id': id},
              });
              onSavedChanged?.call(true);
              reload();
            },
          ),
        const SizedBox(height: 6),
        OnlineLink(
          leading: const ToneIcon(
            Icons.outlined_flag_rounded,
            tone: HanyuTone.amber,
          ),
          'Báo lỗi mục từ',
          OnlineFeedback(api: api, targetKind: 'vocabulary', targetId: id),
        ),
      ],
    ),
  );
}

class OnlineSavedWords extends StatefulWidget {
  const OnlineSavedWords({super.key, required this.api, this.onSavedChanged});
  final LearnerApi api;
  final void Function(String entryId, bool active)? onSavedChanged;
  @override
  State<OnlineSavedWords> createState() => _OnlineSavedWordsState();
}

class _OnlineSavedWordsState extends State<OnlineSavedWords> {
  String status = 'active';
  String? cursor;
  late Future<Json> data = load();

  Future<Json> load() => widget.api.get(
    '/v1/learning-items',
    query: {'status': status, 'cursor': ?cursor},
  );
  void select(String value, String? next) => setState(() {
    status = value;
    cursor = next;
    data = load();
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LearnerTile(
        leading: const ToneIcon(Icons.add_rounded, tone: HanyuTone.green),
        title: 'Thêm từ riêng',
        onTap: () => openOnlinePage(
          context,
          'Thêm từ riêng',
          OnlinePersonalWord(
            api: widget.api,
            onSaved: () {
              if (mounted) select('active', null);
            },
          ),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final (value, label) in [
            ('active', 'Đang ôn'),
            ('archived', 'Đã bỏ lưu'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: status == value,
              onSelected: (_) => select(value, null),
            ),
        ],
      ),
      const SizedBox(height: 8),
      OnlineData(
        future: data,
        retry: () => select(status, cursor),
        content: (page) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (jsonRows(page).isEmpty) const Text('Chưa có từ trong mục này.'),
            for (final row in jsonRows(page))
              LearnerTile(
                title: "${row['hanzi']} · ${row['pinyin'] ?? ''}",
                subtitle: row['vietnamese'] as String? ?? 'Chưa có nghĩa Việt',
                onTap: () async {
                  await openOnlinePage(
                    context,
                    'Từ đã lưu',
                    OnlineLearningItem(
                      api: widget.api,
                      id: row['id'] as String,
                      onStatusChanged: (active) {
                        if (row['entry_id'] case final String id) {
                          widget.onSavedChanged?.call(id, active);
                        }
                      },
                    ),
                  );
                  if (mounted) select(status, cursor);
                },
              ),
            if (cursor != null)
              TextButton(
                onPressed: () => select(status, null),
                child: const Text('Trang đầu'),
              ),
            if (page['next_cursor'] case final String next)
              TextButton(
                onPressed: () => select(status, next),
                child: const Text('Trang tiếp'),
              ),
          ],
        ),
      ),
    ],
  );
}

class OnlineLearningItem extends StatelessWidget {
  const OnlineLearningItem({
    super.key,
    required this.api,
    required this.id,
    this.onStatusChanged,
  });
  final ValueChanged<bool>? onStatusChanged;
  final LearnerApi api;
  final String id;
  String get path => '/v1/learning-items/$id';

  @override
  Widget build(BuildContext context) =>
      OnlineResource(() => api.get(path), (item, reload) {
        final active = item['status'] == 'active';
        final personalId = item['personal_entry_id'] as String?;
        final version = item['version'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WordHeading(
              hanzi: item['hanzi'] as String,
              pinyin: item['pinyin'] as String? ?? '',
              meaning: item['vietnamese'] as String? ?? 'Chưa có nghĩa Việt',
            ),
            const SizedBox(height: 12),
            if (personalId != null)
              LearnerTile(
                leading: const ToneIcon(Icons.edit_rounded),
                title: 'Sửa từ riêng',
                onTap: () async {
                  await openOnlinePage(
                    context,
                    'Sửa từ riêng',
                    OnlinePersonalWord(api: api, item: item),
                  );
                  reload();
                },
              ),
            LearnerTile(
              leading: const ToneIcon(
                Icons.sticky_note_2_rounded,
                tone: HanyuTone.amber,
              ),
              title: 'Thêm ghi chú',
              onTap: () async {
                await openOnlinePage(
                  context,
                  'Ghi chú',
                  _NoteForm(api: api, itemPath: path),
                );
                reload();
              },
            ),
            for (final note in jsonRows(item, 'notes')) ...[
              LearnerTile(
                title: note['text'] as String,
                subtitle: item['selected_note_id'] == note['id']
                    ? 'Ghi chú khi ôn'
                    : 'Ghi chú riêng',
                onTap: () async {
                  await openOnlinePage(
                    context,
                    'Sửa ghi chú',
                    _NoteForm(api: api, itemPath: path, note: note),
                  );
                  reload();
                },
              ),
              if (item['selected_note_id'] != note['id'])
                OnlineAction(
                  label: 'Dùng ghi chú này khi ôn',
                  intent: "note:${note['id']}:$version",
                  submit: (key) async {
                    await api.write('$path/default-note', key, {
                      'expected_version': version,
                      'note_id': note['id'],
                    }, method: 'PATCH');
                    reload();
                  },
                ),
            ],
            if (item['status'] != 'merged') ...[
              const SizedBox(height: 12),
              OnlineAction(
                label: active ? 'Bỏ khỏi ôn tập' : 'Khôi phục vào bộ ôn',
                intent: 'item:$id:$version:$active',
                submit: (key) async {
                  if (active &&
                      !await confirmOnline(
                        context,
                        'Bỏ khỏi ôn tập?',
                        'Ghi chú và lịch đã lưu vẫn có khi khôi phục từ.',
                      )) {
                    return;
                  }
                  await api.write(path, key, {
                    'status': active ? 'archived' : 'active',
                    'expected_version': version,
                  }, method: 'PATCH');
                  onStatusChanged?.call(!active);
                  reload();
                },
              ),
            ],
          ],
        );
      });
}

class OnlinePersonalWord extends StatefulWidget {
  const OnlinePersonalWord({
    super.key,
    required this.api,
    this.item,
    this.sourceTurnId,
    this.initialHanzi,
    this.onSaved,
  });
  final LearnerApi api;
  final VoidCallback? onSaved;
  final Json? item;
  final String? sourceTurnId;
  final String? initialHanzi;
  @override
  State<OnlinePersonalWord> createState() => _OnlinePersonalWordState();
}

class _OnlinePersonalWordState extends State<OnlinePersonalWord> {
  late final hanzi = TextEditingController(
    text: widget.initialHanzi ?? widget.item?['hanzi'] as String?,
  );
  late final pinyin = TextEditingController(
    text: widget.item?['pinyin'] as String?,
  );
  late final meaning = TextEditingController(
    text: widget.item?['vietnamese'] as String?,
  );
  @override
  void dispose() {
    hanzi.dispose();
    pinyin.dispose();
    meaning.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (controller, label, length) in [
        (hanzi, 'Hán tự', 100),
        (pinyin, 'Pinyin', 300),
        (meaning, 'Nghĩa Việt', 1000),
      ])
        TextField(
          controller: controller,
          maxLength: length,
          decoration: InputDecoration(labelText: label),
          onChanged: (_) => setState(() {}),
        ),
      OnlineAction(
        label: 'Lưu từ riêng',
        intent:
            "${widget.item?['personal_version']}:${hanzi.text}:${pinyin.text}:${meaning.text}",
        enabled: hanzi.text.trim().isNotEmpty,
        submit: (key) async {
          final fields = {
            'hanzi': hanzi.text.trim(),
            'pinyin': pinyin.text.trim().isEmpty ? null : pinyin.text.trim(),
            'vietnamese': meaning.text.trim().isEmpty
                ? null
                : meaning.text.trim(),
          };
          if (widget.item case final Json item) {
            await widget.api.write(
              '/v1/personal-entries/${item['personal_entry_id']}',
              key,
              {'expected_version': item['personal_version'], ...fields},
              method: 'PATCH',
            );
          } else {
            await widget.api.write('/v1/learning-items', key, {
              'source': {
                'kind': 'personal_new',
                'personal': {
                  ...fields,
                  'source': widget.sourceTurnId == null
                      ? {'kind': 'manual'}
                      : {
                          'kind': 'roleplay',
                          'resource_id': widget.sourceTurnId,
                        },
                },
              },
            });
          }
          widget.onSaved?.call();
          if (context.mounted) {
            if (widget.sourceTurnId != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Đã lưu từ riêng vào bộ ôn.')),
              );
            }
            Navigator.pop(context);
          }
        },
      ),
    ],
  );
}

class _NoteForm extends StatefulWidget {
  const _NoteForm({required this.api, required this.itemPath, this.note});
  final LearnerApi api;
  final String itemPath;
  final Json? note;
  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  late final text = TextEditingController(
    text: widget.note?['text'] as String?,
  );
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: text,
          maxLines: 5,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Ghi chú của bạn'),
          onChanged: (_) => setState(() {}),
        ),
        OnlineAction(
          label: 'Lưu ghi chú',
          intent: "${note?['version']}:${text.text}",
          enabled: text.text.trim().isNotEmpty,
          submit: (key) async {
            if (note == null) {
              await widget.api.write('${widget.itemPath}/notes', key, {
                'text': text.text.trim(),
              });
            } else {
              await widget.api.write('/v1/notes/${note['id']}', key, {
                'expected_version': note['version'],
                'text': text.text.trim(),
              }, method: 'PATCH');
            }
            if (context.mounted) Navigator.pop(context);
          },
        ),
        if (note != null)
          OnlineAction(
            label: 'Xóa ghi chú',
            intent: "delete:${note['version']}",
            submit: (key) async {
              if (!await confirmOnline(
                context,
                'Xóa ghi chú?',
                'Thao tác này xóa ghi chú khỏi tài khoản.',
              )) {
                return;
              }
              await widget.api.change(
                'DELETE',
                '/v1/notes/${note['id']}',
                key,
                query: {'expected_version': '${note['version']}'},
              );
              if (context.mounted) Navigator.pop(context);
            },
          ),
      ],
    );
  }
}
