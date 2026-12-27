import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_navigation.dart';
import '../../exam/data/local_exam_packages.dart';

import 'admin_illustration_field.dart';
import 'admin_list.dart';
import 'exam_audio_batch.dart';
import 'exam_sheet_import.dart';
import 'online_admin_audio_upload.dart';
import 'online_admin_content_fields.dart';

class AdminAudioPreview extends StatelessWidget {
  const AdminAudioPreview({
    super.key,
    required this.api,
    required this.mediaId,
  });
  final LearnerApi api;
  final String mediaId;

  static bool validId(String id) =>
      RegExp(r'^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$')
          .hasMatch(id);

  @override
  Widget build(BuildContext context) => OnlineAudio(
    key: ValueKey(mediaId),
    label: 'Nghe thử audio',
    secondary: true,
    load: (_) async {
      final data = await api.get('/v1/admin/media/$mediaId/preview');
      return data['url'] as String;
    },
  );
}

class AdminExamFields extends StatelessWidget {
  const AdminExamFields({
    required this.api,
    required this.level,
    required this.content,
    required this.onChanged,
    super.key,
  });

  final LearnerApi api;
  final int level;
  final Json content;
  final ValueChanged<Json> onChanged;

  void _replace(List<Json> rows) {
    rows.sort((a, b) => (a['position'] as int).compareTo(b['position'] as int));
    onChanged({...content, 'questions': rows});
  }

  @override
  Widget build(BuildContext context) {
    final questions = jsonRows(content, 'questions');
    final occupied = questions.map((row) => row['position']).toSet();
    final listening = questions.where((row) => row['kind'] == 'listening');
    final missingAudio = listening
        .where((row) => row['audio_media_id'] == null)
        .length;
    final available = [
      for (var number = 1; number <= 20; number++)
        if (!occupied.contains(number)) number,
    ];

    Future<void> edit([Json? question]) async {
      final result = await showAdminQuestionEditor(
        context,
        api: api,
        questions: questions,
        question: question,
      );
      if (result == null || !context.mounted) return;
      _replace([...questions.where((row) => row != question), result]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminFieldPairs(
          children: [
            for (final (field, label, limit) in [
              ('source', 'Nguồn đề', 500),
              ('license', 'Quyền sử dụng', 2000),
            ])
              AdminTextField(
                key: ValueKey(field),
                label: label,
                value: content[field] as String? ?? '',
                limit: limit,
                onChanged: (text) => onChanged({...content, field: text}),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Câu hỏi (${questions.length}/20)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          '${listening.length}/10 câu nghe · ${questions.length - listening.length}/10 câu đọc',
        ),
        if (missingAudio > 0) ...[
          const SizedBox(height: 4),
          Text('$missingAudio câu nghe cần gắn audio trước khi công bố.'),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Nhập từ Excel'),
              onPressed: () async {
                final imported = await showExamSheetImport(
                  context,
                  current: questions,
                );
                if (imported != null && context.mounted) _replace(imported);
              },
            ),
            if (listening.isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.library_music_outlined),
                label: const Text('Gắn nhiều audio'),
                onPressed: () async {
                  final audio = await showExamAudioBatch(
                    context,
                    api: api,
                    listening: listening.toList(),
                  );
                  if (audio == null || !context.mounted) return;
                  _replace([
                    for (final question in questions)
                      switch (audio[question['position']]) {
                        final String id => {...question, 'audio_media_id': id},
                        null => question,
                      },
                  ]);
                },
              ),
            if (available.isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: const Text('Thêm câu hỏi'),
                onPressed: () => edit(),
              ),
          ],
        ),
        if (questions.isEmpty && level >= 1 && level <= 3) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () {
              final draft = localExamPackages.firstWhere(
                (p) => p.targetLevel == level,
              );
              onChanged({
                ...content,
                'source': draft.sourceRef,
                'questions': [
                  for (final (index, question) in draft.questions.indexed)
                    {
                      'position': index + 1,
                      'kind': question.section.name,
                      'prompt': question.prompt,
                      'options': question.choices,
                      'correct_index': question.correct,
                      'explanation': question.explanation,
                      'audio_media_id': null,
                    },
                ],
              });
            },
            child: const Text('Điền 20 câu từ đề nháp'),
          ),
        ],
        if (questions.isNotEmpty) const SizedBox(height: 8),
        for (final question in questions)
          ListTile(
            key: ValueKey(question['position']),
            title: Text("${question['position']}. ${question['prompt']}"),
            subtitle: Text(
              question['kind'] == 'reading'
                  ? 'Đọc'
                  : question['audio_media_id'] == null
                  ? 'Nghe · chưa có audio'
                  : 'Nghe · đã gắn audio',
            ),
            leading: const Icon(Icons.edit_outlined),
            onTap: () => edit(question),
            trailing: IconButton(
              tooltip: "Bỏ câu ${question['position']}",
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () async {
                if (await confirmOnline(
                      context,
                      'Bỏ câu này khỏi bản nháp?',
                      'Thay đổi có hiệu lực khi lưu phiên bản mới.',
                    ) &&
                    context.mounted) {
                  _replace(questions.where((row) => row != question).toList());
                }
              },
            ),
          ),
      ],
    );
  }
}

Future<Json?> showAdminQuestionEditor(
  BuildContext context, {
  required LearnerApi api,
  required List<Json> questions,
  Json? question,
}) {
  final occupied = questions.map((row) => row['position']).toSet();
  return showDialog<Json>(
    context: context,
    builder: (_) => _QuestionDialog(
      api: api,
      question: question,
      positions: [
        for (var position = 1; position <= 20; position++)
          if (position == question?['position'] || !occupied.contains(position))
            position,
      ],
    ),
  );
}

class _QuestionDialog extends StatefulWidget {
  const _QuestionDialog({
    required this.api,
    required this.question,
    required this.positions,
  });
  final LearnerApi api;
  final Json? question;
  final List<int> positions;
  @override
  State<_QuestionDialog> createState() => _QuestionDialogState();
}

class _QuestionDialogState extends State<_QuestionDialog> {
  final form = GlobalKey<FormState>();
  late int position =
      widget.question?['position'] as int? ?? widget.positions.first;
  late String kind =
      widget.question?['kind'] as String? ??
      (position <= 10 ? 'listening' : 'reading');
  late Json? illustration = widget.question?['illustration'] as Json?;
  late bool illustrationRequired =
      widget.question?['illustration_required'] == true;
  late int correct = widget.question?['correct_index'] as int? ?? 0;
  late final prompt = TextEditingController(
    text: widget.question?['prompt'] as String?,
  );
  late final explanation = TextEditingController(
    text: widget.question?['explanation'] as String?,
  );
  late final audio = TextEditingController(
    text: widget.question?['audio_media_id'] as String?,
  );
  late final options = List.generate(
    4,
    (i) => TextEditingController(
      text: (widget.question?['options'] as List?)?[i] as String?,
    ),
  );

  @override
  void dispose() {
    for (final controller in [prompt, explanation, audio, ...options]) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget field(
    TextEditingController controller,
    String label,
    int limit, {
    int lines = 1,
    bool optional = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      maxLength: limit,
      minLines: 1,
      maxLines: lines,
      decoration: InputDecoration(labelText: label),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) return optional ? null : 'Trường này là bắt buộc.';
        if (optional &&
            !RegExp(r'^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$')
                .hasMatch(text)) {
          return 'Dán mã từ màn Tải audio học liệu.';
        }
        return null;
      },
    ),
  );

  void save() {
    if (!form.currentState!.validate()) return;
    Navigator.of(context).pop({
      'position': position,
      'kind': kind,
      'prompt': prompt.text.trim(),
      'options': [for (final option in options) option.text.trim()],
      'correct_index': correct,
      'explanation': explanation.text.trim(),
      'illustration': illustration,
      'illustration_required': illustrationRequired,
      'audio_media_id': kind == 'listening' && audio.text.trim().isNotEmpty
          ? audio.text.trim()
          : null,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.question == null ? 'Thêm câu hỏi' : 'Sửa câu hỏi'),
    scrollable: true,
    content: SizedBox(
      width: 480,
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              initialValue: position,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Số câu'),
              items: [
                for (final item in widget.positions)
                  DropdownMenuItem(value: item, child: Text('$item')),
              ],
              onChanged: (value) => setState(() => position = value!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Phần thi'),
              items: const [
                DropdownMenuItem(value: 'listening', child: Text('Nghe')),
                DropdownMenuItem(value: 'reading', child: Text('Đọc')),
              ],
              onChanged: (value) => setState(() => kind = value!),
            ),
            const SizedBox(height: 12),
            field(prompt, 'Nội dung câu hỏi', 2000, lines: 3),
            AdminIllustrationField(
              api: widget.api,
              value: illustration,
              onChanged: (value) => setState(() => illustration = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cần ảnh để trả lời'),
              value: illustrationRequired,
              onChanged: (value) =>
                  setState(() => illustrationRequired = value),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < options.length; i++)
              field(options[i], 'Đáp án ${'ABCD'[i]}', 500, lines: 2),
            DropdownButtonFormField<int>(
              initialValue: correct,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Đáp án đúng'),
              items: [
                for (var i = 0; i < 4; i++)
                  DropdownMenuItem(value: i, child: Text('ABCD'[i])),
              ],
              onChanged: (value) => setState(() => correct = value!),
            ),
            const SizedBox(height: 12),
            field(explanation, 'Giải thích sau khi chấm', 4000, lines: 4),
            if (kind == 'listening') ...[
              field(audio, 'Mã audio học liệu', 36, optional: true),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: audio,
                builder: (context, value, _) {
                  final id = value.text.trim();
                  if (!AdminAudioPreview.validId(id)) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AdminAudioPreview(api: widget.api, mediaId: id),
                  );
                },
              ),
              AdminAudioUpload(
                api: widget.api,
                onUploaded: (id) => audio.text = id,
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: save, child: const Text('Áp dụng vào bản soạn')),
    ],
  );
}
