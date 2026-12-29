import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../../shared/widgets/pronunciation_button.dart';
import '../../../shared/widgets/unsaved_changes_guard.dart';
import '../../extended_learning/domain/lesson_types.dart';
import 'admin_delete.dart';
import 'admin_list.dart';
import 'study_lesson_sheet.dart';

/// Writes one skill lesson and moves it through review to publication.
class AdminStudyLessonEditor extends StatefulWidget {
  const AdminStudyLessonEditor({
    required this.api,
    required this.id,
    this.data,
    this.kind = '',
    this.level = 1,
    super.key,
  });
  final LearnerApi api;
  final String id;

  /// The saved lesson, or null when writing a new one.
  final Json? data;
  final String kind;
  final int level;

  @override
  State<AdminStudyLessonEditor> createState() => _AdminStudyLessonEditorState();
}

class _AdminStudyLessonEditorState extends State<AdminStudyLessonEditor> {
  final title = TextEditingController();
  final explanation = TextEditingController();
  final prompt = TextEditingController();
  final text = TextEditingController();
  final pinyin = TextEditingController();
  final feedback = TextEditingController();
  final options = <TextEditingController>[];
  late String kind = widget.kind.isEmpty ? 'grammar' : widget.kind;
  late int level = widget.level;
  int? correct;
  Json? current;
  late String saved;

  String get path => '/v1/admin/study-lessons/${widget.id}';

  @override
  void initState() {
    super.initState();
    if (widget.data case final Json data) {
      _apply(data);
    } else {
      _setOptions(const []);
      saved = jsonEncode(_content);
    }
  }

  void _setOptions(List<Object?> values) {
    // Kept until this frame is over, because the old fields still use them.
    final old = List.of(options);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final field in old) {
        field.dispose();
      }
    });
    options
      ..clear()
      ..addAll([
        for (var index = 0; index < values.length || index < 4; index++)
          TextEditingController(
            text: index < values.length ? values[index] as String : '',
          ),
      ]);
  }

  void _apply(Json data) {
    final content = data['content'] as Json;
    current = data;
    kind = content['kind'] as String;
    level = content['hsk_level'] as int;
    correct = content['correct_index'] as int?;
    for (final (field, key) in [
      (title, 'title'),
      (explanation, 'explanation'),
      (prompt, 'prompt'),
      (text, 'text'),
      (pinyin, 'pinyin'),
      (feedback, 'feedback'),
    ]) {
      field.text = content[key] as String;
    }
    _setOptions(content['options'] as List);
    saved = jsonEncode(_content);
  }

  @override
  void dispose() {
    for (final field in [
      title,
      explanation,
      prompt,
      text,
      pinyin,
      feedback,
      ...options,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  /// What would be saved now. Fields the kind does not use are left out.
  Json get _content {
    final choice = lessonChoiceKinds.contains(kind);
    final given = [for (final field in options) field.text.trim()];
    while (given.isNotEmpty && given.last.isEmpty) {
      given.removeLast();
    }
    return {
      'kind': kind,
      'hsk_level': level,
      'title': title.text.trim(),
      'explanation': explanation.text.trim(),
      'prompt': prompt.text.trim(),
      'text': lessonTextField(kind) == null ? '' : text.text.trim(),
      'pinyin': kind == 'pronunciation' ? pinyin.text.trim() : '',
      'options': choice ? given : <String>[],
      'correct_index': choice ? correct : null,
      'feedback': feedback.text.trim(),
    };
  }

  Future<void> _showRevision(int revision) async {
    try {
      final data = await widget.api.get(path, query: {'revision': '$revision'});
      if (mounted) setState(() => _apply(data));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(onlineError(error))));
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? help,
    int lines = 1,
    int? maxLength,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      controller: controller,
      enabled: enabled,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 6,
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 3,
        counterText: '',
      ),
      onChanged: (_) => setState(() {}),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final row = current;
    final history = row == null ? <Json>[] : jsonRows(row, 'history');
    final latest = history.isEmpty ? 0 : history.first['revision'] as int;
    final revision = row?['revision'] as int? ?? 0;
    final isLatest = revision == latest;
    final status = row?['status'] as String?;
    final locked = history.isNotEmpty && history.first['status'] == 'in_review';
    final content = _content;
    final snapshot = jsonEncode(content);
    final dirty = snapshot != saved;
    final problems = lessonProblems(content);
    final field = lessonTextField(kind);
    final spoken = const {
      'listening',
      'dictation',
      'pronunciation',
    }.contains(kind);

    return UnsavedChangesGuard(
      dirty: dirty,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (row != null) ...[
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AdminStatusChip(
                  status: status,
                  label: '${adminStatus(status)} · v$revision',
                ),
                if (row['published_revision'] case final int live
                    when live != revision)
                  Text('Người học đang thấy v$live', style: muted),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (locked)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                isLatest
                    ? 'Bài đang chờ duyệt. Trả về nháp nếu cần sửa.'
                    : 'Bản mới nhất đang chờ duyệt nên chưa sửa được.',
                style: muted,
              ),
            ),
          AdminSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminFieldPairs(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('kind-$revision'),
                        initialValue: kind,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Dạng bài',
                        ),
                        items: [
                          for (final type in studyLessonTypes.entries)
                            DropdownMenuItem(
                              value: type.key,
                              child: Text(type.value),
                            ),
                        ],
                        onChanged: row == null
                            ? (value) => setState(() => kind = value!)
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('level-$revision'),
                        initialValue: level,
                        decoration: const InputDecoration(labelText: 'Cấp HSK'),
                        items: [
                          for (var value = 1; value <= 6; value++)
                            DropdownMenuItem(
                              value: value,
                              child: Text('HSK $value'),
                            ),
                        ],
                        onChanged: locked
                            ? null
                            : (value) => setState(() => level = value!),
                      ),
                    ),
                  ],
                ),
                _field(title, 'Tên bài', maxLength: 120, enabled: !locked),
                _field(
                  explanation,
                  'Giải thích',
                  help: 'Phần lý thuyết ngắn, hiện trước câu hỏi.',
                  lines: 2,
                  maxLength: 4000,
                  enabled: !locked,
                ),
                if (field != null)
                  _field(
                    text,
                    field.label,
                    help: field.help,
                    lines: kind == 'reading' ? 4 : 1,
                    maxLength: 3000,
                    enabled: !locked,
                  ),
                if (kind == 'pronunciation')
                  _field(
                    pinyin,
                    'Pinyin câu mẫu (không bắt buộc)',
                    maxLength: 500,
                    enabled: !locked,
                  ),
                if (spoken && text.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: PronunciationButton(
                        hanzi: text.text.trim(),
                        soundEnabled: true,
                        showLabel: true,
                        label: 'Nghe thử câu này',
                      ),
                    ),
                  ),
                _field(
                  prompt,
                  'Câu hỏi',
                  lines: 2,
                  maxLength: 1000,
                  enabled: !locked,
                ),
                if (lessonChoiceKinds.contains(kind)) ...[
                  Text('Đáp án', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Chọn nút tròn cạnh đáp án đúng. Cần ít nhất 2 đáp án.',
                    style: muted,
                  ),
                  const SizedBox(height: 12),
                  RadioGroup<int>(
                    groupValue: correct,
                    onChanged: (value) => setState(() => correct = value),
                    child: Column(
                      children: [
                        for (final (index, option) in options.indexed)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                label:
                                    'Đáp án ${String.fromCharCode(65 + index)} là đáp án đúng',
                                child: Radio<int>(
                                  value: index,
                                  enabled: !locked,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: _field(
                                  option,
                                  'Đáp án ${String.fromCharCode(65 + index)}',
                                  maxLength: 300,
                                  enabled: !locked,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
                _field(
                  feedback,
                  'Nhận xét',
                  help: 'Hiện sau khi người học trả lời, dù đúng hay sai.',
                  lines: 2,
                  maxLength: 2000,
                  enabled: !locked,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (dirty && problems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Cần sửa: ${problems.join('; ')}.', style: muted),
            ),
          if (!locked)
            OnlineAction(
              label: isLatest ? 'Lưu bản nháp' : 'Dùng lại bản này làm nháp',
              intent: 'study-lesson:$latest:$snapshot',
              enabled:
                  problems.isEmpty &&
                  (dirty || !isLatest || status == 'withdrawn'),
              submit: (key) async {
                final result = await widget.api.write('$path/draft', key, {
                  'expected_revision': latest,
                  'content': content,
                }, method: 'PUT');
                if (mounted) setState(() => _apply(result));
              },
            ),
          if (row != null) ...[
            const SizedBox(height: 24),
            Text('Công bố', style: theme.textTheme.titleMedium),
            if (dirty) Text('Lưu bản nháp trước đã.', style: muted),
            for (final (target, label) in switch (status) {
              'draft' => [('in_review', 'Gửi duyệt')],
              'in_review' => [
                ('published', 'Công bố cho người học'),
                ('draft', 'Trả về nháp'),
              ],
              'published' => [('withdrawn', 'Thu hồi')],
              'archived' => [('draft', 'Khôi phục bản nháp')],
              _ => <(String, String)>[],
            })
              if (isLatest || target == 'withdrawn')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OnlineAction(
                    label: label,
                    intent: 'study-status:$revision:$status:$target',
                    enabled: !dirty,
                    secondary: target != 'published' && target != 'in_review',
                    submit: (key) async {
                      if (!await confirmOnline(
                        context,
                        '$label?',
                        switch (target) {
                          'published' =>
                            'Người học HSK $level sẽ thấy bài này ngay.',
                          'withdrawn' => 'Người học sẽ không thấy bài này nữa.',
                          _ => 'Thao tác trên phiên bản v$revision.',
                        },
                      )) {
                        return;
                      }
                      final result = await widget.api.write(
                        '$path/status',
                        key,
                        {
                          'revision': revision,
                          'expected_status': status,
                          'status': target,
                        },
                        method: 'PUT',
                      );
                      if (mounted) setState(() => _apply(result));
                    },
                  ),
                ),
            if (status != 'archived' && isLatest) ...[
              const SizedBox(height: 8),
              AdminDeleteButton(
                api: widget.api,
                kind: 'study-lessons',
                id: widget.id,
                title: row['title'] as String,
                enabled: !dirty,
              ),
            ],
            if (history.length > 1) ...[
              const SizedBox(height: 24),
              Text('Lịch sử phiên bản', style: theme.textTheme.titleMedium),
              if (dirty)
                Text('Lưu bản nháp trước khi mở bản khác.', style: muted),
              for (final version in history)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  selected: version['revision'] == revision,
                  title: Text(
                    "v${version['revision']} · ${adminStatus(version['status'])}",
                  ),
                  subtitle: Text(version['title'] as String),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: dirty || version['revision'] == revision
                      ? null
                      : () => _showRevision(version['revision'] as int),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
