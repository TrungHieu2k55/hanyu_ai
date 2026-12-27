import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/files/local_file_handoff.dart';
import '../../../core/files/local_file_transfer_platform.dart' show handoffFile;
import '../../../core/network/learner_api.dart';
import 'admin_sheet.dart';
import 'exam_sheet.dart';

typedef ExamSheetReady = void Function(List<Json> questions, String title);

/// Downloads the template, reads a filled file and previews its questions.
/// Nothing is sent to the server from here.
class ExamSheetPanel extends StatefulWidget {
  const ExamSheetPanel({
    required this.onReady,
    required this.useLabel,
    this.note,
    super.key,
  });
  final ExamSheetReady onReady;
  final String Function(int count) useLabel;
  final String? note;

  @override
  State<ExamSheetPanel> createState() => _ExamSheetPanelState();
}

class _ExamSheetPanelState extends State<ExamSheetPanel> {
  ExamSheetResult? result;
  String? filename, problem;
  bool busy = false;

  Future<void> _template() async {
    FileHandoff? saved;
    try {
      saved = await handoffFile(
        buildExamTemplate(),
        'hanyu-mau-de-thi.xlsx',
        adminSheetMime,
      );
    } catch (_) {
      saved = FileHandoff.unavailable;
    }
    if (mounted && saved == FileHandoff.unavailable) {
      setState(() => problem = 'Chưa tải được file mẫu. Thử lại.');
    }
  }

  Future<void> _pick() async {
    setState(() => busy = true);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Excel / CSV',
            extensions: ['xlsx', 'csv'],
            mimeTypes: [adminSheetMime, 'text/csv'],
          ),
        ],
      );
      if (file == null) return;
      if (await file.length() > adminSheetMaxBytes) {
        throw const AdminSheetException('Tệp lớn hơn 5 MB.');
      }
      final parsed = parseExamSheet(await file.readAsBytes(), file.name);
      if (!mounted) return;
      setState(() {
        result = parsed;
        filename = file.name;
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

  void _use() {
    final name = filename!;
    final title = name
        .substring(0, name.lastIndexOf('.'))
        .replaceAll('_', ' ')
        .trim();
    widget.onReady(
      result!.questions,
      title.length > 200 ? title.substring(0, 200) : title,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parsed = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Mỗi dòng trong file là một câu hỏi, tối đa 20 câu mỗi đề. '
          'Tải file mẫu, điền câu hỏi rồi chọn lại file đó.',
        ),
        if (widget.note case final String note) ...[
          const SizedBox(height: 8),
          Text(note, style: TextStyle(color: colors.onSurfaceVariant)),
        ],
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
        if (parsed != null) ...[
          const Divider(height: 40),
          Text(filename!, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          if (parsed.errors.isNotEmpty) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                'Có ${parsed.errors.length} chỗ cần sửa. '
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
              child: Text(_summary(parsed.questions)),
            ),
            const SizedBox(height: 12),
            for (final question in parsed.questions) _preview(theme, question),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                onPressed: _use,
                icon: const Icon(Icons.check_rounded),
                label: Text(widget.useLabel(parsed.questions.length)),
              ),
            ),
          ],
        ],
      ],
    );
  }

  static String _summary(List<Json> questions) {
    final listening = questions
        .where((question) => question['kind'] == 'listening')
        .length;
    final reading = questions.length - listening;
    return 'Đọc được ${questions.length} câu: $listening nghe, $reading đọc.'
        '${listening == 10 && reading == 10 ? '' : ' Cần đủ 10 nghe và 10 đọc mới công bố được.'}';
  }

  Widget _preview(ThemeData theme, Json question) {
    final options = question['options'] as List;
    final correct = question['correct_index'] as int;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              "${question['position']} · "
              "${question['kind'] == 'listening' ? 'Nghe' : 'Đọc'}",
              style: theme.textTheme.labelLarge,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  question['prompt'] as String,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  "Đáp án ${'ABCD'[correct]}: ${options[correct]}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Returns the questions to put in the draft being edited, or null.
Future<List<Json>?> showExamSheetImport(
  BuildContext context, {
  required List<Json> current,
}) => showDialog<List<Json>>(
  context: context,
  builder: (dialog) => AlertDialog(
    scrollable: true,
    title: const Text('Nhập câu hỏi từ Excel'),
    content: SizedBox(
      width: 560,
      child: ExamSheetPanel(
        note: current.isEmpty
            ? null
            : 'Câu trong file sẽ thay ${current.length} câu đang có. '
                  'Audio và ảnh được giữ nếu số câu, phần thi và câu hỏi không đổi.',
        useLabel: (count) => current.isEmpty
            ? 'Dùng $count câu này'
            : 'Thay bằng $count câu này',
        onReady: (questions, _) =>
            Navigator.pop(dialog, mergeExamQuestions(current, questions)),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: const Text('Đóng'),
      ),
    ],
  ),
);
