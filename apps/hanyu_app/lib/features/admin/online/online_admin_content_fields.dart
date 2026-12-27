import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import 'admin_list.dart';
import 'admin_word_links.dart';
import 'example_suggestions.dart';
import 'pinyin_key.dart';

const _sentenceFields = [
  ('hanzi', 'Hán tự', 500),
  ('pinyin', 'Pinyin', 1000),
  ('vietnamese', 'Nghĩa tiếng Việt', 1000),
];

const emptyAdminSentence = {'hanzi': '', 'pinyin': '', 'vietnamese': ''};

class AdminTextField extends StatelessWidget {
  const AdminTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.limit = 500,
    this.lines = 1,
    this.helperText,
    this.validate,
    this.requiredValue = true,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final int limit;
  final int lines;
  final String? helperText;
  final String? Function(String)? validate;
  final bool requiredValue;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      initialValue: value,
      decoration: InputDecoration(labelText: label, helperText: helperText),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (requiredValue && text.isEmpty) {
          return 'Cần nhập ${label.toLowerCase()}.';
        }
        if (text.length > limit) return 'Vượt quá độ dài cho phép.';
        return validate?.call(text);
      },
      maxLength: limit,
      buildCounter: (
        _, {
        required currentLength,
        required isFocused,
        maxLength,
      }) => currentLength < limit * 0.8 ? null : Text('$currentLength/$limit'),
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 2,
      onChanged: onChanged,
    ),
  );
}

class AdminHskField extends StatelessWidget {
  const AdminHskField({
    super.key,
    required this.level,
    required this.onChanged,
    this.optional = false,
  });

  final int? level;
  final ValueChanged<int?> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownMenu<int>(
      label: const Text('Cấp HSK'),
      initialSelection: level ?? 0,
      onSelected: (value) => onChanged(value == 0 ? null : value),
      dropdownMenuEntries: [
        if (optional) const DropdownMenuEntry(value: 0, label: 'Chưa phân cấp'),
        for (var level = 1; level <= 6; level++)
          DropdownMenuEntry(value: level, label: 'HSK $level'),
      ],
    ),
  );
}

class AdminContentFields extends StatelessWidget {
  const AdminContentFields({
    super.key,
    required this.kind,
    required this.content,
    required this.onChanged,
    this.api,
    this.entryId,
    this.newWord,
    this.advanced = const [],
    this.onSuggestExamples,
    this.examplesRound = 0,
  });

  /// Null while the word is unpublished: AI only works with published words.
  final VoidCallback? onSuggestExamples;

  /// Changes when examples were replaced from outside these fields.
  final int examplesRound;

  /// The characters of a word being created, to check its Pinyin against.
  final String? newWord;
  final List<Widget> advanced;

  final LearnerApi? api;
  final String? entryId;
  final String kind;
  final Json content;
  final ValueChanged<Json> onChanged;

  void _set(String field, Object? value) =>
      onChanged({...content, field: value});

  List<Widget> _fields(
    Json values,
    List<(String, String, int)> fields,
    ValueChanged<Json> changed,
  ) => [
    for (final (key, label, limit) in fields)
      AdminTextField(
        key: ValueKey(key),
        label: label,
        limit: limit,
        value: values[key] as String? ?? '',
        onChanged: (value) => changed({...values, key: value}),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final vocabulary = kind == 'vocabulary';
    final examples = vocabulary ? jsonRows(content, 'examples') : <Json>[];
    final written = examples.where((row) => !isBlankExample(row)).length;
    final hskField = AdminHskField(
      level: content['hsk_level'] as int?,
      optional: vocabulary || content['hsk_level'] == null,
      onChanged: (value) {
        if (!vocabulary && value == null) return;
        _set('hsk_level', value);
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (vocabulary) ...[
          AdminTextField(
            key: const ValueKey('pinyin_display'),
            label: 'Pinyin',
            limit: 300,
            helperText: 'Gõ nǐ hǎo hoặc ni3 hao3 đều được.',
            value: content['pinyin_display'] as String? ?? '',
            validate: (value) => switch (newWord) {
              final String hanzi => readPinyin(value, hanzi).problem,
              null => null,
            },
            onChanged: (value) => _set('pinyin_display', value),
          ),
          ..._fields(content, [
            ('vietnamese', 'Nghĩa tiếng Việt', 1000),
          ], onChanged),
          AdminFieldPairs(
            children: [
              AdminTextField(
                label: 'Từ loại',
                requiredValue: false,
                value: content['part_of_speech'] as String? ?? '',
                limit: 100,
                onChanged: (value) =>
                    _set('part_of_speech', value.trim().isEmpty ? null : value),
              ),
              hskField,
            ],
          ),
          _WordStudyDetails(
            api: api,
            entryId: entryId,
            level: content['hsk_level'] as int? ?? 1,
            details: content['study_details'] as Json? ?? {},
            onChanged: (value) => _set('study_details', value),
          ),
          _ExampleHeading(
            count: written,
            full: written >= maxWordExamples,
            onSuggest: onSuggestExamples,
          ),
          for (final (index, example) in examples.indexed)
            Card(
              key: ValueKey('example:$index:${examples.length}:$examplesRound'),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            example['provenance'] is Map
                                ? 'Ví dụ ${index + 1} · AI tạo'
                                : 'Ví dụ ${index + 1}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              _set('examples', [...examples]..removeAt(index)),
                          child: const Text('Bỏ ví dụ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._fields(example, _sentenceFields, (value) {
                      final updated = [...examples];
                      updated[index] = value;
                      _set('examples', updated);
                    }),
                    AdminTextField(
                      label: 'Tách cụm từ để ghép câu',
                      requiredValue: false,
                      helperText: 'Ví dụ: 我 / 安排 / 了 / 会议 / 。',
                      value: (example['tokens'] as List? ?? []).join(' / '),
                      onChanged: (value) {
                        final tokens = value
                            .split('/')
                            .map((item) => item.trim())
                            .where((item) => item.isNotEmpty)
                            .toList();
                        final updated = [...examples];
                        final next = {...example};
                        if (tokens.isEmpty) {
                          next.remove('tokens');
                        } else {
                          next['tokens'] = tokens;
                        }
                        updated[index] = next;
                        _set('examples', updated);
                      },
                    ),
                  ],
                ),
              ),
            ),
          if (examples.length < maxWordExamples)
            OutlinedButton(
              onPressed: () =>
                  _set('examples', [...examples, emptyAdminSentence]),
              child: const Text('Thêm ví dụ'),
            ),
          const SizedBox(height: 16),
        ] else ...[
          AdminFieldPairs(
            children: _fields(content, [
              ('learner_role', 'Vai người học', 500),
              ('ai_role', 'Vai trợ giảng', 500),
            ], onChanged),
          ),
          ..._fields(content, [
            ('goal', 'Mục tiêu hội thoại', 1000),
          ], onChanged),
          Text('Câu mở đầu', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ..._fields(
            content['opening'] as Json,
            _sentenceFields,
            (value) => _set('opening', value),
          ),
          AdminTextField(
            label: 'Hướng dẫn nhập vai và quy tắc tình huống',
            limit: 10000,
            lines: 4,
            value: content['system_prompt'] as String,
            onChanged: (value) => _set('system_prompt', value),
          ),
          AdminScenarioWords(
            api: api,
            level: content['hsk_level'] as int? ?? 1,
            entryIds: List<String>.from(
              content['vocabulary_entry_ids'] as List? ?? const [],
            ),
            onChanged: (value) => _set('vocabulary_entry_ids', value),
          ),
          _ReferenceTurns(
            turns: (content['reference_turns'] as Json?) ?? const {},
            onChanged: (value) => _set('reference_turns', value),
          ),
        ],
        if (!vocabulary) hskField,
        const SizedBox(height: 8),
        Text(
          'Nguồn và quyền sử dụng',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        AdminFieldPairs(
          children: _fields(
            content,
            vocabulary
                ? [
                    ('source_name', 'Tên nguồn', 500),
                    ('license', 'Quyền sử dụng', 2000),
                  ]
                : [
                    ('source', 'Nguồn nội dung', 500),
                    ('license', 'Quyền sử dụng', 2000),
                  ],
            onChanged,
          ),
        ),
        if (vocabulary)
          ExpansionTile(
            title: const Text('Tùy chọn nâng cao'),
            subtitle: const Text('Để trống, app tự điền.'),
            childrenPadding: const EdgeInsets.only(top: 12),
            children: [
              ...advanced,
              for (final (key, label, limit) in const [
                ('source_external_id', 'Mã từ ở nguồn', 200),
                ('source_version', 'Phiên bản nguồn', 100),
              ])
                AdminTextField(
                  key: ValueKey(key),
                  label: label,
                  limit: limit,
                  requiredValue: false,
                  value: content[key] as String? ?? '',
                  onChanged: (value) => _set(key, value),
                ),
            ],
          ),
      ],
    );
  }
}

class _ExampleHeading extends StatelessWidget {
  const _ExampleHeading({
    required this.count,
    required this.full,
    required this.onSuggest,
  });
  final int count;
  final bool full;
  final VoidCallback? onSuggest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = onSuggest == null
        ? 'AI gợi ý dùng được sau khi từ này được công bố.'
        : full
        ? 'Đã đủ $maxWordExamples câu. Bỏ bớt một câu để thêm câu mới.'
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Câu ví dụ ($count/$maxWordExamples)',
                style: theme.textTheme.titleMedium,
              ),
              OutlinedButton.icon(
                onPressed: full ? null : onSuggest,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: const Text('AI gợi ý ví dụ'),
              ),
            ],
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                hint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReferenceTurns extends StatelessWidget {
  const _ReferenceTurns({required this.turns, required this.onChanged});
  final Json turns;
  final ValueChanged<Json> onChanged;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    maintainState: true,
    title: const Text('Câu gợi ý theo lượt'),
    subtitle: Text('${turns.length} lượt có câu gợi ý'),
    children: [
      for (final index in List.generate(8, (index) => (index + 1).toString()))
        if (turns[index] case final Json turn)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Lượt $index'),
                AdminTextField(
                  key: ValueKey('prompt-$index'),
                  label: 'Gợi ý bằng tiếng Việt',
                  limit: 300,
                  value: turn['prompt_vi'] as String,
                  onChanged: (value) => onChanged({
                    ...turns,
                    index: {...turn, 'prompt_vi': value},
                  }),
                ),
                AdminTextField(
                  key: ValueKey('answers-$index'),
                  label: 'Câu Hán tự chấp nhận, mỗi câu một dòng',
                  limit: 4000,
                  lines: 2,
                  value: (turn['accepted'] as List).join(
                    String.fromCharCode(10),
                  ),
                  validate: (value) {
                    final lines = _lines(value);
                    return lines.length > 8 ||
                            lines.toSet().length != lines.length ||
                            lines.any((line) => line.length > 500)
                        ? 'Tối đa 8 câu khác nhau, mỗi câu tối đa 500 ký tự.'
                        : null;
                  },
                  onChanged: (value) => onChanged({
                    ...turns,
                    index: {...turn, 'accepted': _lines(value)},
                  }),
                ),
                TextButton(
                  onPressed: () => onChanged({...turns}..remove(index)),
                  child: const Text('Bỏ gợi ý của lượt'),
                ),
              ],
            ),
          )
        else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => onChanged({
                ...turns,
                index: {'prompt_vi': '', 'accepted': <String>[]},
              }),
              child: Text('Thêm gợi ý lượt $index'),
            ),
          ),
    ],
  );

  static List<String> _lines(String value) => value
      .split(String.fromCharCode(10))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

class _WordStudyDetails extends StatefulWidget {
  const _WordStudyDetails({
    required this.api,
    required this.entryId,
    required this.level,
    required this.details,
    required this.onChanged,
  });
  final LearnerApi? api;
  final String? entryId;
  final int level;
  final Json details;
  final ValueChanged<Json> onChanged;
  @override
  State<_WordStudyDetails> createState() => _WordStudyDetailsState();
}

class _WordStudyDetailsState extends State<_WordStudyDetails> {
  String relation = 'confusable';
  final names = <String, String>{};
  @override
  Widget build(BuildContext context) {
    final details = widget.details;
    final related = (details['related'] as List? ?? const []).cast<Json>();
    return ExpansionTile(
      title: const Text('Cấu tạo và từ liên quan'),
      children: [
        for (final (field, label, limit) in [
          ('topic', 'Chủ đề', 100),
          ('radical', 'Bộ thủ', 100),
          ('structure', 'Cấu tạo', 300),
        ])
          AdminTextField(
            label: label,
            value: details[field] as String? ?? '',
            limit: limit,
            requiredValue: false,
            onChanged: (value) => widget.onChanged({...details, field: value}),
          ),
        for (final (index, row) in related.indexed)
          ListTile(
            title: Text(switch (row['kind']) {
              'synonym' => 'Đồng nghĩa',
              'antonym' => 'Trái nghĩa',
              _ => 'Dễ nhầm',
            }),
            subtitle: switch (names[row['entry_id']]) {
              final String name => Text(name),
              null => AdminWordName(
                key: ValueKey(row['entry_id']),
                api: widget.api,
                entryId: row['entry_id'] as String,
              ),
            },
            trailing: IconButton(
              tooltip: 'Bỏ liên kết',
              icon: const Icon(Icons.close),
              onPressed: () => widget.onChanged({
                ...details,
                'related': [...related]..removeAt(index),
              }),
            ),
          ),
        if (widget.api != null && related.length < 10) ...[
          DropdownButtonFormField<String>(
            initialValue: relation,
            decoration: const InputDecoration(labelText: 'Loại liên kết'),
            items: const [
              DropdownMenuItem(value: 'confusable', child: Text('Dễ nhầm')),
              DropdownMenuItem(value: 'synonym', child: Text('Đồng nghĩa')),
              DropdownMenuItem(value: 'antonym', child: Text('Trái nghĩa')),
            ],
            onChanged: (value) => setState(() => relation = value!),
          ),
          const SizedBox(height: 12),
          AdminWordSearch(
            api: widget.api!,
            level: widget.level,
            canAdd: (id) =>
                id != widget.entryId &&
                !related.any(
                  (item) => item['entry_id'] == id && item['kind'] == relation,
                ),
            onAdd: (word) {
              names[word['entry_id'] as String] =
                  "${word['hanzi']} · ${word['vietnamese']}";
              widget.onChanged({
                ...details,
                'related': [
                  ...related,
                  {'kind': relation, 'entry_id': word['entry_id']},
                ],
              });
            },
          ),
        ],
      ],
    );
  }
}
