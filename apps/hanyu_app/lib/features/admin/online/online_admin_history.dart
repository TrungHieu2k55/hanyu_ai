part of 'online_admin.dart';

Future<Json?> _showHistory(
  BuildContext context, {
  required LearnerApi api,
  required String kind,
  required String id,
  required Json data,
  required bool canReuse,
}) => showDialog<Json>(
  context: context,
  builder: (_) => _RevisionHistory(
    api: api,
    kind: kind,
    id: id,
    latestId: (data['latest'] as Json)['id'] as String,
    liveId: data['published_revision_id'] as String?,
    canReuse: canReuse,
  ),
);

class _RevisionHistory extends StatefulWidget {
  const _RevisionHistory({
    required this.api,
    required this.kind,
    required this.id,
    required this.latestId,
    required this.liveId,
    required this.canReuse,
  });
  final LearnerApi api;
  final String kind;
  final String id;
  final String latestId;
  final String? liveId;
  final bool canReuse;

  @override
  State<_RevisionHistory> createState() => _RevisionHistoryState();
}

class _RevisionHistoryState extends State<_RevisionHistory> {
  final before = <int?>[null];
  String? current;
  String get path => '/v1/admin/catalog/${widget.kind}/${widget.id}/revisions';

  @override
  Widget build(BuildContext context) {
    final selected = current;
    return AlertDialog(
      title: Text(
        selected == null ? 'Lịch sử phiên bản' : 'Nội dung phiên bản',
      ),
      scrollable: true,
      content: SizedBox(
        width: 570,
        child: selected == null
            ? OnlineResource(
                key: ValueKey(before.last),
                () => widget.api.get(
                  path,
                  query: {
                    if (before.last case final int version)
                      'before': version.toString(),
                  },
                ),
                (data, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (jsonRows(data).isEmpty)
                      const Text('Không có phiên bản trong trang này.'),
                    for (final row in jsonRows(data))
                      ListTile(
                        title: Text('Phiên bản ${row['revision']}'),
                        subtitle: Text(
                          [
                            if (row['id'] == widget.liveId) 'Đang công bố',
                            if (row['id'] == widget.latestId) 'Mới nhất',
                            adminStatus(row['status']),
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () =>
                            setState(() => current = row['id'] as String),
                      ),
                    if (before.length > 1 || data['next_before'] != null)
                      Wrap(
                        spacing: 12,
                        children: [
                          OutlinedButton(
                            onPressed: before.length > 1
                                ? () => setState(before.removeLast)
                                : null,
                            child: const Text('Trang trước'),
                          ),
                          OutlinedButton(
                            onPressed: data['next_before'] == null
                                ? null
                                : () => setState(
                                    () =>
                                        before.add(data['next_before'] as int),
                                  ),
                            child: const Text('Trang sau'),
                          ),
                        ],
                      ),
                  ],
                ),
              )
            : OnlineResource(
                key: ValueKey(selected),
                () => widget.api.get('$path/$selected'),
                (data, _) {
                  final content = data['content'] as Json;
                  final version = data['revision'] as Json;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Phiên bản ${version['revision']} · ${adminStatus(version['status'])}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 14),
                      _HistoryContent(
                        api: widget.api,
                        kind: widget.kind,
                        content: content,
                      ),
                      if (widget.canReuse) ...[
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, content),
                          child: const Text(
                            'Dùng nội dung này làm bản nháp mới',
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
      actions: [
        if (selected != null)
          TextButton(
            onPressed: () => setState(() => current = null),
            child: const Text('Quay lại lịch sử'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    );
  }
}

class _HistoryContent extends StatelessWidget {
  const _HistoryContent({
    required this.api,
    required this.kind,
    required this.content,
  });
  final LearnerApi api;
  final String kind;
  final Json content;

  @override
  Widget build(BuildContext context) {
    final keys = switch (kind) {
      'vocabulary' => [
        ('pinyin_display', 'Pinyin'),
        ('vietnamese', 'Nghĩa Việt'),
        ('hsk_level', 'Cấp HSK'),
        ('part_of_speech', 'Từ loại'),
        ('source_name', 'Nguồn'),
        ('source_version', 'Phiên bản nguồn'),
        ('source_external_id', 'Mã tại nguồn'),
        ('license', 'Quyền sử dụng'),
      ],
      'scenarios' => [
        ('learner_role', 'Vai người học'),
        ('ai_role', 'Vai trợ giảng'),
        ('goal', 'Mục tiêu'),
        ('hsk_level', 'Cấp HSK'),
        ('system_prompt', 'Hướng dẫn nhập vai'),
        ('source', 'Nguồn'),
        ('license', 'Quyền sử dụng'),
      ],
      _ => [('source', 'Nguồn đề'), ('license', 'Quyền sử dụng')],
    };
    final opening = content['opening'] as Json?;
    final examples = content['examples'] == null
        ? const <Json>[]
        : jsonRows(content, 'examples');
    final questions = content['questions'] == null
        ? const <Json>[]
        : jsonRows(content, 'questions');
    final refs = content['reference_turns'] as Json?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, label) in keys)
          if (content[key] case final Object value)
            _HistoryValue(label: label, value: value.toString()),
        if (content['duration_seconds'] case final int seconds)
          _HistoryValue(label: 'Thời lượng', value: '${seconds ~/ 60} phút'),
        if (content['illustration'] case final Json image) ...[
          LearningIllustration(api: api, image: image, admin: true),
          if (image['source'] case final String source)
            _HistoryValue(label: 'Nguồn ảnh', value: source),
          const SizedBox(height: 12),
        ],
        if (opening != null)
          _HistoryValue(label: 'Câu mở đầu', value: _readSentence(opening)),
        for (final (index, example) in examples.indexed)
          _HistoryValue(
            label: 'Ví dụ ${index + 1}',
            value: _readSentence(example),
          ),
        if (content['vocabulary_entry_ids'] case final List items) ...[
          Text(
            'Từ vựng trong hội thoại',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          if (items.isEmpty) const Text('Chưa chọn từ nào'),
          for (final id in items.cast<String>())
            AdminWordName(key: ValueKey(id), api: api, entryId: id),
          const SizedBox(height: 9),
        ],
        if (refs != null)
          for (final entry in refs.entries)
            _HistoryValue(
              label: 'Gợi ý lượt ${entry.key}',
              value: [
                (entry.value as Json)['prompt_vi'],
                ...((entry.value as Json)['accepted'] as List),
              ].join(String.fromCharCode(10)),
            ),
        for (final question in questions)
          ExpansionTile(
            title: Text(
              'Câu ${question['position']}. ${question['prompt'] as String}',
            ),
            children: [
              for (final (index, option)
                  in (question['options'] as List).indexed)
                ListTile(
                  title: Text('${'ABCD'[index]}. ${option as String}'),
                  trailing: index == question['correct_index']
                      ? const Icon(
                          Icons.check_rounded,
                          semanticLabel: 'Đáp án đúng',
                        )
                      : null,
                ),
              _HistoryValue(
                label: 'Giải thích',
                value: question['explanation'] as String,
              ),
              if (question['illustration'] case final Json image) ...[
                LearningIllustration(api: api, image: image, admin: true),
                if (image['source'] case final String source)
                  _HistoryValue(label: 'Nguồn ảnh', value: source),
                const SizedBox(height: 12),
              ],
              if (question['audio_media_id'] case final String audio)
                AdminAudioPreview(api: api, mediaId: audio),
            ],
          ),
      ],
    );
  }

  static String _readSentence(Json item) => [
    item['hanzi'],
    item['pinyin'],
    item['vietnamese'],
  ].whereType<String>().join(String.fromCharCode(10));
}

class _HistoryValue extends StatelessWidget {
  const _HistoryValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        SelectableText(value),
      ],
    ),
  );
}
