import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/learning_illustration.dart';
import '../../../shared/online/online_navigation.dart';
import '../../../shared/online/online_widgets.dart';

class AdminIllustrationField extends StatefulWidget {
  const AdminIllustrationField({
    required this.api,
    required this.value,
    required this.onChanged,
    this.label = 'Ảnh minh họa',
    this.pickImage,
    super.key,
  });

  final LearnerApi api;
  final Json? value;
  final ValueChanged<Json?> onChanged;
  final String label;
  final Future<XFile?> Function()? pickImage;

  @override
  State<AdminIllustrationField> createState() => _AdminIllustrationFieldState();
}

class _AdminIllustrationFieldState extends State<AdminIllustrationField> {
  static const _types = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'webp': 'image/webp',
  };

  XFile? picked;
  String? selectionError;

  Future<void> _pick() async {
    try {
      final file =
          await (widget.pickImage?.call() ??
              openFile(
                acceptedTypeGroups: [
                  XTypeGroup(
                    label: 'Ảnh học liệu',
                    extensions: _types.keys.toList(),
                    mimeTypes: _types.values.toSet().toList(),
                  ),
                ],
              ));
      if (!mounted || file == null) return;
      final mime = _types[file.name.split('.').last.toLowerCase()];
      final size = await file.length();
      if (!mounted) return;
      setState(() {
        selectionError = mime == null || size <= 0 || size > 5 * 1024 * 1024
            ? 'Chọn tệp JPEG, PNG hoặc WebP có dung lượng từ 1 byte đến 5 MB.'
            : null;
        picked = selectionError == null ? file : null;
      });
    } on Exception {
      if (mounted) {
        setState(() => selectionError = 'Chưa mở được tệp ảnh. Hãy thử lại.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final file = picked;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.label, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (value != null) ...[
            LearningIllustration(api: widget.api, image: value, admin: true),
            const SizedBox(height: 12),
            for (final (key, label) in [
              ('alt', 'Mô tả tiếng Việt của ảnh'),
              ('source', 'Nguồn hoặc quyền sử dụng ảnh'),
            ]) ...[
              TextFormField(
                key: ValueKey((value['media_id'], key)),
                initialValue: value[key] as String?,
                maxLength: 500,
                decoration: InputDecoration(labelText: label),
                validator: (text) => text == null || text.trim().isEmpty
                    ? 'Vui lòng nhập nội dung.'
                    : null,
                onChanged: (text) =>
                    widget.onChanged({...widget.value!, key: text}),
              ),
              const SizedBox(height: 8),
            ],
          ],
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.image_outlined),
                label: Text(value == null ? 'Chọn ảnh' : 'Chọn ảnh thay thế'),
              ),
              if (value != null)
                TextButton(
                  onPressed: () async {
                    final confirmed = await confirmOnline(
                      context,
                      'Gỡ ảnh khỏi bản soạn?',
                      'Thay đổi có hiệu lực khi bạn lưu bản nháp và công bố phiên bản mới.',
                    );
                    if (context.mounted && confirmed) widget.onChanged(null);
                  },
                  child: const Text('Gỡ ảnh'),
                ),
            ],
          ),
          if (selectionError != null)
            Semantics(liveRegion: true, child: Text(selectionError!)),
          if (file != null) ...[
            const SizedBox(height: 8),
            Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            OnlineAction(
              label: 'Tải ảnh lên',
              intent: file.name,
              key: ObjectKey(file),
              submit: (key) async {
                final data = await widget.api.upload(
                  '/v1/admin/learning-images',
                  key,
                  field: 'file',
                  bytes: await file.readAsBytes(),
                  mime: _types[file.name.split('.').last.toLowerCase()]!,
                  filename: file.name,
                );
                if (!mounted || !identical(file, picked)) return;
                widget.onChanged({
                  'media_id': data['media_id'],
                  'alt': '',
                  'source': '',
                });
                setState(() => picked = null);
              },
            ),
          ],
        ],
      ),
    );
  }
}
