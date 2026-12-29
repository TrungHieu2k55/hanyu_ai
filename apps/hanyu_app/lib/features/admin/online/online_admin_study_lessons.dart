import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../extended_learning/domain/lesson_types.dart';
import 'admin_delete.dart';
import 'admin_list.dart';
import 'admin_review.dart';
import 'study_lesson_editor.dart';
import 'study_lesson_import.dart';
import 'study_lesson_sheet.dart';

const _path = '/v1/admin/study-lessons';

IconData _kindIcon(Object? kind) => switch (kind) {
  'reading' => Icons.article_outlined,
  'listening' => Icons.headphones_outlined,
  'dictation' => Icons.hearing_outlined,
  'pronunciation' => Icons.mic_none_rounded,
  'sentence_order' => Icons.reorder_rounded,
  'pinyin' => Icons.graphic_eq_rounded,
  'radical' => Icons.extension_outlined,
  _ => Icons.rule_rounded,
};

/// Lessons of one skill each: grammar, reading, listening and the others.
class OnlineAdminStudyLessons extends StatefulWidget {
  const OnlineAdminStudyLessons({required this.api, super.key});
  final LearnerApi api;

  @override
  State<OnlineAdminStudyLessons> createState() =>
      _OnlineAdminStudyLessonsState();
}

class _OnlineAdminStudyLessonsState extends State<OnlineAdminStudyLessons> {
  static const _pageSize = 30;
  String kind = '', level = '', status = '', term = '';
  int offset = 0;
  Timer? debounce;
  late Future<Json> data = _load();

  Future<Json> _load() => widget.api.get(
    _path,
    query: {
      if (kind.isNotEmpty) 'kind': kind,
      if (level.isNotEmpty) 'hsk_level': level,
      if (status.isNotEmpty) 'status': status,
      if (term.isNotEmpty) 'q': term,
      'offset': '$offset',
      'limit': '$_pageSize',
    },
  );

  void _refresh() => setState(() {
    data = _load();
  });

  void _filter(VoidCallback change) {
    change();
    offset = 0;
    _refresh();
  }

  void _turnTo(int value) {
    offset = value;
    _refresh();
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<void> _open(String title, Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AdminTheme(
          child: Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: SizedBox(width: double.infinity, child: page),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _delete(Json row) async {
    final gone = await showAdminDelete(
      context,
      api: widget.api,
      kind: 'study-lessons',
      id: row['id'] as String,
      title: row['title'] as String,
      alreadyHidden: row['status'] == 'archived',
    );
    if (gone && mounted) _refresh();
  }

  Widget _preview(Json data) {
    final content = data['content'] as Json;
    final kind = content['kind'] as String;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminValue(
          label: 'Dạng bài',
          value: '${studyLessonTypes[kind]} · HSK ${content['hsk_level']}',
        ),
        for (final (key, label) in [
          ('explanation', 'Giải thích'),
          ('text', lessonTextField(kind)?.label ?? 'Nội dung'),
          ('pinyin', 'Pinyin'),
          ('prompt', 'Câu hỏi'),
        ])
          if (content[key] case final String value when value.isNotEmpty)
            AdminValue(label: label, value: value),
        for (final (index, option) in (content['options'] as List).indexed)
          AdminValue(
            label: index == content['correct_index']
                ? 'Đáp án ${String.fromCharCode(65 + index)} · Đúng'
                : 'Đáp án ${String.fromCharCode(65 + index)}',
            value: option as String,
          ),
        AdminValue(label: 'Nhận xét', value: content['feedback'] as String),
      ],
    );
  }

  Widget _choice(
    String label,
    String value,
    Map<String, String> options,
    void Function(String) apply,
  ) => DropdownMenu<String>(
    label: Text(label),
    initialSelection: value,
    onSelected: (selected) {
      if (selected != null && selected != value) {
        _filter(() => apply(selected));
      }
    },
    dropdownMenuEntries: [
      const DropdownMenuEntry(value: '', label: 'Tất cả'),
      for (final option in options.entries)
        DropdownMenuEntry(value: option.key, label: option.value),
    ],
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => _open(
              'Thêm bài luyện',
              AdminStudyLessonEditor(
                api: widget.api,
                id: 'lesson-${const Uuid().v4()}',
                kind: kind,
                level: int.tryParse(level) ?? 1,
              ),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Thêm bài'),
          ),
          OutlinedButton.icon(
            onPressed: () => _open(
              'Nhập bài luyện từ Excel',
              Builder(
                builder: (page) => StudyLessonImport(
                  api: widget.api,
                  onSaved: () => Navigator.pop(page),
                ),
              ),
            ),
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Nhập từ Excel'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      const AdminReviewGuide(),
      const SizedBox(height: 16),
      TextField(
        maxLength: 150,
        decoration: const InputDecoration(
          labelText: 'Tìm theo tên bài',
          prefixIcon: Icon(Icons.search),
          counterText: '',
        ),
        onChanged: (value) {
          debounce?.cancel();
          debounce = Timer(const Duration(milliseconds: 350), () {
            if (term != value.trim()) _filter(() => term = value.trim());
          });
        },
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _choice('Dạng bài', kind, studyLessonTypes, (value) => kind = value),
          _choice('Cấp HSK', level, {
            for (var value = 1; value <= 6; value++) '$value': 'HSK $value',
          }, (value) => level = value),
          _choice('Trạng thái', status, {
            for (final value in const [
              'draft',
              'in_review',
              'published',
              'withdrawn',
              'archived',
            ])
              value: adminStatus(value),
          }, (value) => status = value),
        ],
      ),
      const SizedBox(height: 16),
      OnlineData(
        future: data,
        retry: _refresh,
        content: (result) {
          final next = result['next_offset'] as int?;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminList(
                columns: const [
                  ('Cấp HSK', 72),
                  ('Trạng thái và phiên bản', 208),
                ],
                empty: 'Chưa có bài phù hợp. Chọn Thêm bài, hoặc nhập nhiều bài từ Excel.',
                rows: [
                  for (final row in jsonRows(result))
                    AdminListRow(
                      icon: _kindIcon(row['kind']),
                      title: row['title'] as String,
                      subtitle: studyLessonTypes[row['kind']] ?? '',
                      cells: [
                        Text('HSK ${row['hsk_level']}'),
                        AdminStatusChip(
                          status: row['status'],
                          label:
                              "${adminStatus(row['status'])} · v${row['revision']}",
                        ),
                      ],
                      action: AdminNextStep.has(row['status'])
                          ? AdminNextStep(
                              key: ValueKey((
                                row['id'],
                                row['revision'],
                                row['status'],
                              )),
                              status: row['status'],
                              title: row['title'] as String,
                              load: () => widget.api.get(
                                '$_path/${row['id']}',
                                query: {'revision': '${row['revision']}'},
                              ),
                              preview: _preview,
                              move: (from, to, key) => widget.api.write(
                                '$_path/${row['id']}/status',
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
                      onTap: () => _open(
                        'Sửa bài luyện',
                        OnlineResource(
                          () => widget.api.get('$_path/${row['id']}'),
                          (data, _) => AdminStudyLessonEditor(
                            api: widget.api,
                            id: row['id'] as String,
                            data: data,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (offset > 0 || next != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Trang ${offset ~/ _pageSize + 1}'),
                      OutlinedButton(
                        onPressed: offset == 0
                            ? null
                            : () => _turnTo(offset - _pageSize),
                        child: const Text('Trang trước'),
                      ),
                      OutlinedButton(
                        onPressed: next == null ? null : () => _turnTo(next),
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
