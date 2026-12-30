import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'admin_delete.dart';
import 'admin_list.dart';
import 'admin_review.dart';
import 'lesson_example_drafts.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/learning_illustration.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/learner_surface.dart';

String _status(Object? value) =>
    value == 'published' ? 'Đang công bố' : adminStatus(value);

class _LessonSurface extends StatelessWidget {
  const _LessonSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LearnerSurface(
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class OnlineAdminPathLessons extends StatefulWidget {
  const OnlineAdminPathLessons({required this.api, super.key});
  final LearnerApi api;
  @override
  State<OnlineAdminPathLessons> createState() => _OnlineAdminPathLessonsState();
}

class _OnlineAdminPathLessonsState extends State<OnlineAdminPathLessons> {
  int level = 1;
  int offset = 0;
  bool deleted = false;
  late Future<Json> data = _load();

  Future<Json> _load() => widget.api.get(
    '/v1/admin/path-lessons',
    query: {
      'hsk_level': '$level',
      'offset': '$offset',
      'limit': '30',
      if (deleted) 'status': 'archived',
    },
  );

  void _refresh() => setState(() {
    data = _load();
  });

  Future<void> _delete(Json row) async {
    final gone = await showAdminDelete(
      context,
      api: widget.api,
      kind: 'lessons',
      id: row['id'] as String,
      title: row['title'] as String,
      alreadyHidden: row['status'] == 'archived',
    );
    if (gone && mounted) _refresh();
  }

  Widget _preview(Json data) {
    final words = jsonRows(data, 'words');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminValue(
          label: 'Vị trí',
          value: 'HSK ${data['hsk_level']} · Bài số ${data['position']}',
        ),
        AdminValue(
          label: 'Từ trong bài (${words.length})',
          value: [
            for (final word in words)
              [
                word['hanzi'],
                word['pinyin'],
                word['vietnamese'],
                if (word['live'] == false) 'từ này đã đổi hoặc bị gỡ',
              ].whereType<String>().join(' · '),
          ].join('\n'),
        ),
      ],
    );
  }

  Future<void> _open(String id, {bool create = false}) async {
    await openOnlinePage(
      context,
      create ? 'Tạo bài HSK' : 'Biên soạn bài HSK',
      _LessonEditor(api: widget.api, id: id, level: level, create: create),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var value = 1; value <= 6; value++)
            ChoiceChip(
              label: Text('HSK $value'),
              selected: value == level,
              onSelected: (_) => setState(() {
                level = value;
                offset = 0;
                data = _load();
              }),
            ),
          const SizedBox(width: 8),
          FilterChip(
            avatar: deleted
                ? null
                : const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Đã xóa'),
            selected: deleted,
            onSelected: (value) => setState(() {
              deleted = value;
              offset = 0;
              data = _load();
            }),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          onPressed: () => _open('lesson-${const Uuid().v4()}', create: true),
          icon: const Icon(Icons.add),
          label: const Text('Tạo bài học'),
        ),
      ),
      const SizedBox(height: 12),
      const AdminReviewGuide(),
      const SizedBox(height: 16),
      OnlineData(
        future: data,
        retry: _refresh,
        content: (result) {
          final rows = jsonRows(result);
          final next = result['next_offset'] as int?;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminList(
                columns: const [
                  ('Cấp HSK', 72),
                  ('Số từ', 72),
                  ('Trạng thái và phiên bản', 208),
                ],
                empty: deleted
                    ? 'Không có bài nào đã xóa ở cấp này.'
                    : 'Chưa có bài học ở cấp này. Chọn Tạo bài học để bắt đầu.',
                rows: [
                  for (final row in rows)
                    AdminListRow(
                      icon: Icons.menu_book_outlined,
                      title: row['title'] as String,
                      subtitle: 'Bài số ${row['position']}',
                      cells: [
                        Text('HSK ${row['hsk_level']}'),
                        Text('${row['word_count']} từ'),
                        AdminStatusChip(
                          status: row['status'],
                          label:
                              "${adminStatus(row['status'])} · v${row['revision']}",
                        ),
                      ],
                      action:
                          AdminNextStep.has(row['status']) &&
                              (row['word_count'] as int) >= 4
                          ? AdminNextStep(
                              key: ValueKey((
                                row['id'],
                                row['revision'],
                                row['status'],
                              )),
                              status: row['status'],
                              title: row['title'] as String,
                              load: () => widget.api.get(
                                '/v1/admin/path-lessons/${row['id']}',
                                query: {'revision': '${row['revision']}'},
                              ),
                              preview: _preview,
                              move: (from, to, key) => widget.api.write(
                                '/v1/admin/path-lessons/${row['id']}/status',
                                key,
                                {
                                  'revision': row['revision'],
                                  'expected_status': from,
                                  'status': to,
                                },
                                method: 'PUT',
                              ),
                              onMoved: _refresh,
                            )
                          : null,
                      onDelete: () => _delete(row),
                      onTap: () => _open(row['id'] as String),
                    ),
                ],
              ),
              if (offset > 0 || next != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Trang ${offset ~/ 30 + 1}'),
                      OutlinedButton(
                        onPressed: offset == 0
                            ? null
                            : () => setState(() {
                                offset -= 30;
                                data = _load();
                              }),
                        child: const Text('Trang trước'),
                      ),
                      OutlinedButton(
                        onPressed: next == null
                            ? null
                            : () => setState(() {
                                offset = next;
                                data = _load();
                              }),
                        child: const Text('Trang sau'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _LessonEditor extends StatefulWidget {
  const _LessonEditor({
    required this.api,
    required this.id,
    required this.level,
    required this.create,
  });
  final LearnerApi api;
  final String id;
  final int level;
  final bool create;
  @override
  State<_LessonEditor> createState() => _LessonEditorState();
}

class _LessonEditorState extends State<_LessonEditor> {
  final title = TextEditingController();
  final position = TextEditingController(text: '1');
  final search = TextEditingController();
  final selected = <Json>[];
  static const modes = {
    'auto': 'Tự động',
    'meaning': 'Chọn nghĩa',
    'fill': 'Điền từ',
  };
  List<String> quiz = List.filled(5, 'auto');
  int offset = 0;
  String term = '';
  List<String> _modesOf(Json row) =>
      (row['quiz_modes'] as List?)?.cast<String>().toList() ??
      List.filled(5, 'auto');
  late int level = widget.level;
  Json? current;
  late Future<Json> loading = _load();
  Future<Json>? matches;
  String get path => '/v1/admin/path-lessons/${widget.id}';
  bool get editingAllowed => current?['status'] != 'in_review';

  Future<Json> _load({int? revision}) async {
    if (widget.create && current == null) return {};
    final result = await widget.api.get(
      path,
      query: revision == null ? null : {'revision': '$revision'},
    );
    if (mounted) _apply(result);
    return result;
  }

  void _apply(Json result) {
    current = result;
    matches = null;
    quiz = _modesOf(result);
    title.text = result['title'] as String;
    position.text = result['position'].toString();
    level = result['hsk_level'] as int;
    selected
      ..clear()
      ..addAll(jsonRows(result, 'words'));
  }

  void _search({int pageOffset = 0}) => setState(() {
    if (pageOffset == 0) term = search.text.trim();
    offset = pageOffset;
    matches = widget.api.get(
      '/v1/admin/path-words',
      query: {
        'hsk_level': '$level',
        'limit': '30',
        'offset': '$offset',
        'q': term,
      },
    );
  });

  void _move(int index, int target) => setState(() {
    selected.insert(target, selected.removeAt(index));
  });

  @override
  void dispose() {
    title.dispose();
    position.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnlineData(
    future: loading,
    retry: () => setState(() {
      loading = _load();
    }),
    content: (_) {
      final row = current;
      final history = row == null ? <Json>[] : jsonRows(row, 'history');
      final latest = history.isEmpty ? 0 : history.first['revision'] as int;
      final revision = row?['revision'] as int? ?? 0;
      final isLatest = revision == latest;
      final status = row?['status'] as String?;
      final dirty =
          row == null ||
          title.text.trim() != row['title'] ||
          int.tryParse(position.text) != row['position'] ||
          level != row['hsk_level'] ||
          quiz.join(',') != _modesOf(row).join(',') ||
          selected.map((word) => word['entry_id']).join(',') !=
              jsonRows(row, 'words').map((word) => word['entry_id']).join(',');
      final meanings = selected
          .map((word) => word['vietnamese'])
          .toSet()
          .length;
      final ready = selected.length >= 4 && meanings >= 4;
      final order = int.tryParse(position.text) ?? 0;
      final missing = <String>[
        if (title.text.trim().isEmpty) 'Nhập tên bài học.',
        if (order < 1 || order > 100000) 'Nhập thứ tự bài từ 1 đến 100.000.',
        if (selected.isEmpty) 'Bấm dấu + để thêm ít nhất 1 từ vào bản nháp.',
      ];
      final valid =
          editingAllowed &&
          isLatest &&
          missing.isEmpty &&
          selected.length <= 15 &&
          (dirty ||
              status == 'withdrawn' ||
              selected.any((word) => word['live'] == false));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LessonSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  row == null
                      ? 'Bài học mới'
                      : 'v$revision · ${_status(status)}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (row?['published_revision'] != null)
                  Text("Đang công bố: v${row!['published_revision']}"),
                const SizedBox(height: 16),
                TextField(
                  controller: title,
                  enabled: editingAllowed && isLatest,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Tên bài học'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: level,
                  decoration: const InputDecoration(labelText: 'Cấp HSK'),
                  items: [
                    for (var i = 1; i <= 6; i++)
                      DropdownMenuItem(value: i, child: Text('HSK $i')),
                  ],
                  onChanged: editingAllowed && isLatest && selected.isEmpty
                      ? (value) => setState(() {
                          level = value!;
                          matches = null;
                        })
                      : null,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: position,
                  enabled: editingAllowed && isLatest,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Thứ tự bài'),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Từ trong bài (${selected.length}/15)',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Lưu nháp từ 1 từ. Để gửi duyệt, chọn 4–15 từ cùng cấp HSK có ví dụ và ít nhất 4 nghĩa khác nhau.',
          ),
          const SizedBox(height: 8),
          if (editingAllowed && isLatest) ...[
            TextField(
              controller: search,
              decoration: const InputDecoration(labelText: 'Tìm từ đã công bố'),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _search,
              icon: const Icon(Icons.search),
              label: const Text('Tìm từ'),
            ),
            if (matches != null) ...[
              const SizedBox(height: 12),
              OnlineData(
                future: matches!,
                retry: () => _search(pageOffset: offset),
                content: (result) {
                  final words = jsonRows(result);
                  final available = words
                      .where(
                        (word) => !selected.any(
                          (item) => item['entry_id'] == word['entry_id'],
                        ),
                      )
                      .take(15 - selected.length)
                      .toList();
                  return _LessonSurface(
                    child: Column(
                      children: [
                        Text(
                          'HSK $level · ${words.length} kết quả trên trang · Đã chọn ${selected.length}/15',
                        ),
                        if (term.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              search.clear();
                              _search();
                            },
                            child: const Text('Xem tất cả từ cùng cấp'),
                          ),
                        if (term.isEmpty &&
                            offset == 0 &&
                            result['next_offset'] == null &&
                            words.length < 4)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'Kho HSK $level còn thiếu ${4 - words.length} từ đủ điều kiện. Vào Từ vựng, thêm hoặc nhập CSV rồi công bố từ có ví dụ tiếng Trung và nghĩa Việt.',
                            ),
                          ),
                        if (available.isNotEmpty)
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => selected.addAll(available)),
                            icon: const Icon(Icons.playlist_add),
                            label: Text('Thêm ${available.length} từ vào bài'),
                          ),
                        for (final word in words)
                          ListTile(
                            title: Text(word['hanzi'] as String),
                            subtitle: Text(word['vietnamese'] as String? ?? ''),
                            trailing: IconButton(
                              tooltip: 'Thêm từ',
                              icon: Icon(
                                selected.any(
                                      (item) =>
                                          item['entry_id'] == word['entry_id'],
                                    )
                                    ? Icons.check_circle
                                    : Icons.add_circle_outline,
                              ),
                              onPressed:
                                  selected.length >= 15 ||
                                      selected.any(
                                        (item) =>
                                            item['entry_id'] ==
                                            word['entry_id'],
                                      )
                                  ? null
                                  : () => setState(() => selected.add(word)),
                            ),
                          ),
                        if (offset > 0 || result['next_offset'] != null)
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: offset == 0
                                    ? null
                                    : () => _search(pageOffset: offset - 30),
                                child: const Text('Từ trang trước'),
                              ),
                              TextButton(
                                onPressed: result['next_offset'] is int
                                    ? () => _search(
                                        pageOffset:
                                            result['next_offset'] as int,
                                      )
                                    : null,
                                child: const Text('Từ trang sau'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
          const SizedBox(height: 12),
          if (editingAllowed &&
              isLatest &&
              selected.any((word) => word['live'] == true))
            OutlinedButton.icon(
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Soạn ví dụ theo nhóm'),
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => LessonExampleDrafts(
                  api: widget.api,
                  words: selected
                      .where((word) => word['live'] == true)
                      .toList(),
                  level: level,
                ),
              ),
            ),
          if (selected.isNotEmpty)
            _LessonSurface(
              child: Column(
                children: [
                  for (final (index, word) in selected.indexed)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ExpansionTile(
                          key: ValueKey(word['revision_id']),
                          tilePadding: EdgeInsets.zero,
                          title: Text(
                            "${index + 1}. ${word['hanzi']} · ${word['vietnamese']}",
                          ),
                          subtitle: Text(
                            word['live'] == false
                                ? 'Phiên bản từ đã thay đổi'
                                : word['pinyin'] as String,
                          ),
                          children: [
                            if (word['illustration'] case final Json image)
                              LearningIllustration(
                                api: widget.api,
                                image: image,
                                admin: true,
                              ),
                            if (word['example_hanzi']
                                case final String example) ...[
                              Text(
                                example,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text(word['example_vietnamese'] as String? ?? ''),
                            ],
                            PronunciationButton(
                              hanzi: word['hanzi'] as String,
                              soundEnabled: true,
                              showLabel: true,
                            ),
                          ],
                        ),
                        if (editingAllowed && isLatest)
                          Wrap(
                            alignment: WrapAlignment.end,
                            children: [
                              IconButton(
                                tooltip: 'Lên',
                                icon: const Icon(Icons.arrow_upward),
                                onPressed: index == 0
                                    ? null
                                    : () => _move(index, index - 1),
                              ),
                              IconButton(
                                tooltip: 'Xuống',
                                icon: const Icon(Icons.arrow_downward),
                                onPressed: index + 1 == selected.length
                                    ? null
                                    : () => _move(index, index + 1),
                              ),
                              IconButton(
                                tooltip: 'Bỏ khỏi bài',
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    setState(() => selected.removeAt(index)),
                              ),
                            ],
                          ),
                        if (index + 1 < selected.length)
                          const Divider(height: 1),
                      ],
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Kiểm tra cuối bài',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Mỗi nghĩa khác nhau tạo một câu, tối đa 5 câu. Chế độ tự động chọn dạng câu theo ví dụ.',
          ),
          if (selected.length < 4)
            Text('Cần thêm ${4 - selected.length} từ để gửi duyệt.')
          else if (meanings < 4)
            const Text('Cần ít nhất 4 nghĩa khác nhau.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (index, mode) in quiz.take(meanings).indexed)
                SizedBox(
                  width: 196,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('quiz-$revision-$index'),
                    initialValue: mode,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: 'Câu ${index + 1}'),
                    items: [
                      for (final option in modes.entries)
                        DropdownMenuItem(
                          value: option.key,
                          child: Text(option.value),
                        ),
                    ],
                    onChanged: editingAllowed && isLatest
                        ? (value) => setState(() => quiz[index] = value!)
                        : null,
                  ),
                ),
            ],
          ),
          if (ready && dirty)
            const Text('Lưu bản nháp để cập nhật câu hỏi trước khi gửi duyệt.'),
          if (row != null && !dirty && row['preview'] != null)
            for (final (index, question) in jsonRows(row, 'preview').indexed)
              ExpansionTile(
                title: Text("Câu ${index + 1} · ${question['hanzi']}"),
                subtitle: Text(
                  question['kind'] == 'fill' ? 'Điền từ' : 'Chọn nghĩa',
                ),
                children: [
                  for (final (i, option)
                      in (question['options'] as List).indexed)
                    ListTile(
                      title: Text('${String.fromCharCode(65 + i)}. $option'),
                    ),
                ],
              ),
          const SizedBox(height: 16),
          if (editingAllowed && isLatest)
            for (final message in missing) Text(message),
          OnlineAction(
            label: 'Lưu bản nháp mới',
            intent:
                'path:$latest:$level:${quiz.join(',')}:${title.text}:${position.text}:${selected.map((w) => w['entry_id']).join(',')}',
            enabled: valid,
            submit: (key) async {
              final result = await widget.api.write('$path/draft', key, {
                'expected_revision': latest,
                'quiz_modes': quiz,
                'title': title.text.trim(),
                'position': int.parse(position.text),
                'hsk_level': level,
                'entry_ids': selected.map((word) => word['entry_id']).toList(),
              }, method: 'PUT');
              if (mounted) setState(() => _apply(result));
            },
          ),
          if (row != null) ...[
            const SizedBox(height: 16),
            Text(
              'Quy trình xuất bản',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (status == 'draft' || status == 'in_review')
              Text(
                !isLatest
                    ? 'Mở bản v$latest trong lịch sử để tiếp tục.'
                    : dirty
                    ? 'Lưu thay đổi trước khi gửi duyệt.'
                    : !ready
                    ? 'Đã lưu v$revision. Cần ít nhất 4 từ với 4 nghĩa khác nhau.'
                    : status == 'draft'
                    ? 'Đã lưu v$revision · ${selected.length} từ · Sẵn sàng gửi duyệt'
                    : 'Bản v$revision đang chờ duyệt. Kiểm tra các câu trước khi công bố.',
              ),
            for (final (target, label) in switch (status) {
              'draft' => [('in_review', 'Gửi duyệt')],
              'in_review' => [
                ('draft', 'Trả về nháp'),
                ('published', 'Công bố'),
              ],
              'published' => [('withdrawn', 'Thu hồi')],
              'archived' => [('draft', 'Khôi phục bản nháp')],
              _ => <(String, String)>[],
            })
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OnlineAction(
                  label: label,
                  intent: 'path-status:$revision:$status:$target',
                  enabled:
                      !dirty &&
                      (isLatest || target == 'withdrawn') &&
                      (ready ||
                          (target != 'in_review' && target != 'published')),
                  secondary: target != 'published' && target != 'in_review',
                  submit: (key) async {
                    if (!await confirmOnline(
                      context,
                      '$label?',
                      'Thao tác trên phiên bản v$revision.',
                    )) {
                      return;
                    }
                    final result = await widget.api.write('$path/status', key, {
                      'revision': revision,
                      'expected_status': status,
                      'status': target,
                    }, method: 'PUT');
                    if (mounted) setState(() => _apply(result));
                  },
                ),
              ),
            if (status != 'archived' && isLatest) ...[
              const SizedBox(height: 8),
              AdminDeleteButton(
                api: widget.api,
                kind: 'lessons',
                id: widget.id,
                title: row['title'] as String,
                enabled: !dirty,
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Lịch sử phiên bản',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final version in history)
              ListTile(
                title: Text(
                  "v${version['revision']} · ${_status(version['status'])}",
                ),
                subtitle: Text("${version['word_count']} từ"),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() {
                  loading = _load(revision: version['revision'] as int);
                }),
              ),
          ],
        ],
      );
    },
  );
}
