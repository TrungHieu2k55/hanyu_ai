import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/widgets/async_commit_button.dart';

class AdminAudioUpload extends StatefulWidget {
  const AdminAudioUpload({
    required this.api,
    this.onUploaded,
    this.onBusyChanged,
    this.attached = false,
    super.key,
  });
  final bool attached;
  final ValueChanged<bool>? onBusyChanged;
  final ValueChanged<String>? onUploaded;
  final LearnerApi api;
  @override
  State<AdminAudioUpload> createState() => _AdminAudioUploadState();
}

class _AdminAudioUploadState extends State<AdminAudioUpload> {
  XFile? retryFile;
  String? uploadedName;
  String? packageMediaId;
  bool busy = false;
  static const types = {
    'wav': 'audio/wav',
    'mp3': 'audio/mpeg',
    'm4a': 'audio/mp4',
    'ogg': 'audio/ogg',
  };

  Future<void> chooseAndUpload(String key) async {
    final picked =
        retryFile ??
        await openFile(
          acceptedTypeGroups: [
            XTypeGroup(label: 'Audio', extensions: types.keys.toList()),
          ],
        );
    if (!mounted || picked == null) return;
    final mime = types[picked.name.split('.').last.toLowerCase()];
    if (mime == null) {
      throw const LearnerApiError(
        'INVALID_FILE',
        'Chọn WAV, MP3, M4A hoặc OGG.',
      );
    }
    // Retry the same file with the same operation key after a network error.
    setState(() => retryFile = picked);
    final uploaded = await widget.api.upload(
      '/v1/admin/media',
      key,
      field: 'file',
      bytes: await picked.readAsBytes(),
      mime: mime,
      filename: picked.name,
      fields: {'kind': 'learning_audio'},
    );
    if (!mounted) return;
    final id = uploaded['media_id'] as String;
    setState(() {
      retryFile = null;
      uploadedName = picked.name;
      if (widget.onUploaded == null) packageMediaId = id;
    });
    widget.onUploaded?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final standalone = widget.onUploaded == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            widget.attached || standalone && uploadedName != null
                ? uploadedName ?? 'Đã gắn audio'
                : 'Chọn tệp WAV, MP3, M4A hoặc OGG.',
          ),
        ),
        AsyncCommitButton(
          secondary: true,
          label: widget.attached ? 'Thay audio' : 'Chọn audio',
          busyLabel: 'Đang tải audio…',
          intentKey: 'learning_audio',
          describeError: onlineError,
          onBusyChanged: (value) {
            setState(() => busy = value);
            widget.onBusyChanged?.call(value);
          },
          onCommit: chooseAndUpload,
        ),
        if (!busy && retryFile != null)
          TextButton(
            onPressed: () => setState(() => retryFile = null),
            child: Text('Bỏ tệp ${retryFile!.name}'),
          ),
        if (packageMediaId != null)
          SelectableText('Mã audio dùng cho gói JSON: $packageMediaId'),
      ],
    );
  }
}
