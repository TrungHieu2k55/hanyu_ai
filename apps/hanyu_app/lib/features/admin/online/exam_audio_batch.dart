import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/widgets/async_commit_button.dart';

const examAudioTypes = {
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'm4a': 'audio/mp4',
  'ogg': 'audio/ogg',
};

/// The question a file name points at: `cau-3.mp3`, `Câu 03.mp3`, `3.mp3`.
/// Null when the name holds several numbers and none is marked as a question.
int? questionInFilename(String name) {
  final dot = name.lastIndexOf('.');
  final base = (dot > 0 ? name.substring(0, dot) : name).toLowerCase();
  final marked = RegExp(
    r'(?:câu|cau|question|q)[\s._-]*(?:số|so)?[\s._-]*0*(\d{1,3})(?!\d)',
  ).allMatches(base).toList();
  final found = marked.length == 1
      ? marked
      : RegExp(r'0*(\d+)').allMatches(base).toList();
  return found.length == 1 ? int.tryParse(found.single[1]!) : null;
}

class _Item {
  _Item(this.file, this.position);
  final XFile file;
  int? position;
  String? mediaId;
  final key = const Uuid().v4();
}

/// Uploads several audio files and returns the media ID for each question.
Future<Map<int, String>?> showExamAudioBatch(
  BuildContext context, {
  required LearnerApi api,
  required List<Json> listening,
}) async {
  final files = await openFiles(
    acceptedTypeGroups: [
      XTypeGroup(label: 'Audio', extensions: examAudioTypes.keys.toList()),
    ],
  );
  if (files.isEmpty || !context.mounted) return null;
  return showDialog<Map<int, String>>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _AudioBatchDialog(api: api, listening: listening, files: files),
  );
}

class _AudioBatchDialog extends StatefulWidget {
  const _AudioBatchDialog({
    required this.api,
    required this.listening,
    required this.files,
  });
  final LearnerApi api;
  final List<Json> listening;
  final List<XFile> files;

  @override
  State<_AudioBatchDialog> createState() => _AudioBatchDialogState();
}

class _AudioBatchDialogState extends State<_AudioBatchDialog> {
  late final questions = {
    for (final question in widget.listening)
      question['position'] as int: question,
  };
  late final items = _match();
  bool busy = false;

  List<_Item> _match() {
    final taken = <int>{};
    final matched = [
      for (final file in widget.files)
        _Item(file, switch (questionInFilename(file.name)) {
          final int number
              when questions.containsKey(number) && taken.add(number) =>
            number,
          _ => null,
        }),
    ];
    return matched
      ..sort((a, b) => (a.position ?? 99).compareTo(b.position ?? 99));
  }

  Iterable<_Item> get chosen => items.where((item) => item.position != null);

  bool get repeated =>
      chosen.map((item) => item.position).toSet().length != chosen.length;

  Future<void> _upload(String _) async {
    for (final item in chosen.toList()) {
      // Files that already went up are not sent again after an error.
      if (item.mediaId != null) continue;
      final mime = examAudioTypes[item.file.name.split('.').last.toLowerCase()];
      if (mime == null) {
        throw LearnerApiError(
          'INVALID_FILE',
          '${item.file.name}: chọn WAV, MP3, M4A hoặc OGG.',
        );
      }
      final Json saved;
      try {
        saved = await widget.api.upload(
          '/v1/admin/media',
          item.key,
          field: 'file',
          bytes: await item.file.readAsBytes(),
          mime: mime,
          filename: item.file.name,
          fields: {'kind': 'learning_audio'},
        );
      } catch (error) {
        throw LearnerApiError(
          'UPLOAD_FAILED',
          '${item.file.name}: ${onlineError(error)}',
        );
      }
      if (!mounted) return;
      setState(() => item.mediaId = saved['media_id'] as String);
    }
    if (!mounted) return;
    Navigator.pop(context, {
      for (final item in chosen) item.position!: item.mediaId!,
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = chosen.length;
    final done = chosen.where((item) => item.mediaId != null).length;
    final replaced = chosen
        .where((item) => questions[item.position]!['audio_media_id'] != null)
        .length;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Gắn audio cho câu nghe'),
        content: SizedBox(
          width: 560,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'App ghép theo số trong tên file, ví dụ cau-3.mp3 vào câu 3. '
                'Kiểm tra lại trước khi gắn.',
              ),
              const SizedBox(height: 16),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DropdownButtonFormField<int>(
                    initialValue: item.position ?? 0,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: item.file.name,
                      suffixIcon: item.mediaId == null
                          ? null
                          : const Icon(
                              Icons.check_rounded,
                              semanticLabel: 'Đã tải lên',
                            ),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 0,
                        child: Text('Không dùng file này'),
                      ),
                      for (final question in widget.listening)
                        DropdownMenuItem(
                          value: question['position'] as int,
                          child: Text(
                            "Câu ${question['position']}. ${question['prompt']}",
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) => setState(
                            () => item.position = value == 0 ? null : value,
                          ),
                  ),
                ),
              if (repeated)
                Text(
                  'Có hai file đang chọn cùng một câu.',
                  style: TextStyle(color: colors.error),
                )
              else if (replaced > 0)
                Text('$replaced câu đã có audio sẽ được thay bằng file mới.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          IntrinsicWidth(
            child: AsyncCommitButton(
              label: 'Gắn $count audio',
              busyLabel: 'Đang tải $done/$count…',
              intentKey: 'exam-audio',
              describeError: onlineError,
              enabled: count > 0 && !repeated,
              onBusyChanged: (value) => setState(() => busy = value),
              onCommit: _upload,
            ),
          ),
        ],
      ),
    );
  }
}
