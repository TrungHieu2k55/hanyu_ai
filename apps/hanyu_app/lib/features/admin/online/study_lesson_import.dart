import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';
import '../../extended_learning/domain/lesson_types.dart';
import 'admin_list.dart';
import 'admin_sheet.dart';
import 'admin_sheet_file.dart';
import 'study_lesson_sheet.dart';

/// Reads lessons from Excel, shows them, then saves all of them or none.
class StudyLessonImport extends StatefulWidget {
  const StudyLessonImport({
    required this.api,
    required this.onSaved,
    super.key,
  });
  final LearnerApi api;
  final VoidCallback onSaved;

  @override
  State<StudyLessonImport> createState() => _StudyLessonImportState();
}

class _StudyLessonImportState extends State<StudyLessonImport> {
  // The server refuses requests over 64 KiB.
  static const _maxBytes = 62 * 1024;

  LessonSheetResult? result;
  String? filename, problem;
  bool busy = false;

  Future<void> _template() async {
    final saved = await saveAdminTemplate(
      buildLessonTemplate(),
      'hanyu-mau-bai-luyen.xlsx',
    );
    if (mounted && !saved) {
      setState(() => problem = 'Chưa tải được file mẫu. Thử lại.');
    }
  }

  Future<void> _pick() async {
    setState(() => busy = true);
    try {
      final file = await pickAdminSheet();
      if (file == null) return;
      final (bytes, name) = file;
      final parsed = parseLessonSheet(bytes, name);
      if (parsed.errors.isEmpty &&
          utf8.encode(jsonEncode(parsed.lessons)).length > _maxBytes) {
        throw const AdminSheetException(
          'Nội dung quá dài cho một lần nhập. Hãy chia thành hai file.',
        );
      }
      if (!mounted) return;
      setState(() {
        result = parsed;
        filename = name;
        problem = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        result = null;
        filename = null;
        problem = error is AdminSheetException
            ? error.message
            : 'Chưa mở được tệp. Thử lại.';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _save(List<Json> lessons, {required bool publish}) => OnlineAction(
    label: publish
        ? 'Lưu và công bố ${lessons.length} bài'
        : 'Lưu ${lessons.length} bản nháp',
    intent: 'study-import:$publish:${jsonEncode(lessons).hashCode}',
    secondary: publish,
    submit: (key) async {
      if (publish &&
          !await confirmOnline(
            context,
            'Công bố ${lessons.length} bài?',
            'Người học sẽ thấy các bài này ngay, không qua bước duyệt.',
          )) {
        return;
      }
      await widget.api.write('/v1/admin/study-lessons', key, {
        'publish': publish,
        'items': lessons,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            publish
                ? 'Đã công bố ${lessons.length} bài.'
                : 'Đã lưu ${lessons.length} bản nháp.',
          ),
        ),
      );
      widget.onSaved();
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parsed = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Mỗi dòng là một bài, tối đa $lessonSheetMaxRows bài mỗi lần. '
                'File mẫu có trang Ví dụ với đủ các dạng bài.',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _template,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Tải file mẫu'),
                  ),
                  FilledButton.icon(
                    onPressed: busy ? null : _pick,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(
                      parsed == null ? 'Chọn file Excel' : 'Chọn file khác',
                    ),
                  ),
                ],
              ),
              if (problem case final String message) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(message, style: TextStyle(color: colors.error)),
                ),
              ],
            ],
          ),
        ),
        if (parsed != null) ...[
          const SizedBox(height: 20),
          Text(filename!, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (parsed.errors.isNotEmpty) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                'Có ${parsed.errors.length} dòng cần sửa. '
                'Sửa trong Excel, lưu lại rồi chọn file lần nữa.',
                style: TextStyle(color: colors.error),
              ),
            ),
            const SizedBox(height: 12),
            for (final error in parsed.errors)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(error),
              ),
          ] else ...[
            Semantics(
              liveRegion: true,
              child: Text(
                'Đọc được ${parsed.lessons.length} bài. Xem lại trước khi lưu.',
              ),
            ),
            const SizedBox(height: 12),
            AdminSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, lesson) in parsed.lessons.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    _preview(theme, lesson),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _save(parsed.lessons, publish: false),
            const SizedBox(height: 8),
            _save(parsed.lessons, publish: true),
          ],
        ],
      ],
    );
  }

  Widget _preview(ThemeData theme, Json lesson) {
    final options = lesson['options'] as List;
    final correct = lesson['correct_index'] as int?;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: adminListPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(lesson['title'] as String, style: theme.textTheme.titleSmall),
          Text(
            "${studyLessonTypes[lesson['kind']]} · HSK ${lesson['hsk_level']}",
            style: muted,
          ),
          const SizedBox(height: 4),
          if ((lesson['text'] as String).isNotEmpty)
            Text(
              lesson['text'] as String,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          Text(
            lesson['prompt'] as String,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (correct != null)
            Text(
              "Đáp án ${'ABCD'[correct]}: ${options[correct]}",
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
        ],
      ),
    );
  }
}
