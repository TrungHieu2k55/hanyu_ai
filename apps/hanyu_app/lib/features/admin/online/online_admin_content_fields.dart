import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';
import 'admin_list.dart';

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
  });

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
          ..._fields(content, [
            ('pinyin_display', 'Pinyin có dấu', 300),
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
          for (final (index, example) in examples.indexed)
            Card(
              key: ValueKey('example:$index:${examples.length}'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Ví dụ ${index + 1}'),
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
                    TextButton(
                      onPressed: () =>
                          _set('examples', [...examples]..removeAt(index)),
                      child: const Text('Bỏ ví dụ'),
                    ),
                  ],
                ),
              ),
            ),
          if (examples.length < 5)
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
          AdminTextField(
            label: 'Mã mục từ liên kết, mỗi mã một dòng',
            requiredValue: false,
            lines: 2,
            limit: 4000,
            value: (content['vocabulary_entry_ids'] as List).join(
              String.fromCharCode(10),
            ),
            onChanged: (value) => _set(
              'vocabulary_entry_ids',
              value
                  .split(String.fromCharCode(10))
                  .map((id) => id.trim())
                  .where((id) => id.isNotEmpty)
                  .toList(),
            ),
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
                    ('source_external_id', 'Mã mục từ tại nguồn', 200),
                    ('source_version', 'Phiên bản nguồn', 100),
                    ('license', 'Quyền sử dụng', 2000),
                  ]
                : [
                    ('source', 'Nguồn nội dung', 500),
                    ('license', 'Quyền sử dụng', 2000),
                  ],
            onChanged,
          ),
        ),
      ],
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
  final search = TextEditingController();
  late int level = widget.level;
  String relation = 'confusable';
  final names = <String, String>{};
  Future<Json>? results;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _search() => setState(() {
    results = widget.api!.get(
      '/v1/admin/path-words',
      query: {'hsk_level': '$level', 'q': search.text.trim(), 'limit': '30'},
    );
  });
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
            subtitle: Text(
              names[row['entry_id']] ?? row['entry_id'].toString(),
            ),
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
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            initialValue: level,
            decoration: const InputDecoration(
              labelText: 'Cấp HSK của từ liên quan',
            ),
            items: [
              for (var i = 1; i <= 6; i++)
                DropdownMenuItem(value: i, child: Text('HSK $i')),
            ],
            onChanged: (value) => setState(() {
              level = value!;
              results = null;
            }),
          ),
          TextField(
            controller: search,
            decoration: const InputDecoration(labelText: 'Tìm từ đã công bố'),
            onChanged: (_) {
              if (results != null) setState(() => results = null);
            },
            onSubmitted: (_) => _search(),
          ),
          TextButton(onPressed: _search, child: const Text('Tìm từ liên quan')),
          if (results != null)
            OnlineData(
              future: results!,
              retry: _search,
              content: (result) => Column(
                children: [
                  for (final word in jsonRows(result))
                    ListTile(
                      title: Text(word['hanzi'] as String),
                      subtitle: Text(word['vietnamese'] as String),
                      trailing: IconButton(
                        tooltip: 'Thêm liên kết',
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed:
                            word['entry_id'] == widget.entryId ||
                                related.any(
                                  (item) =>
                                      item['entry_id'] == word['entry_id'] &&
                                      item['kind'] == relation,
                                )
                            ? null
                            : () {
                                names[word['entry_id'] as String] =
                                    "${word['hanzi']} · ${word['vietnamese']}";
                                widget.onChanged({
                                  ...details,
                                  'related': [
                                    ...related,
                                    {
                                      'kind': relation,
                                      'entry_id': word['entry_id'],
                                    },
                                  ],
                                });
                              },
                      ),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
