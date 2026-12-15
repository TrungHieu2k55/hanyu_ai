import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/network/learner_api.dart';
import '../../../shared/online/online_widgets.dart';

class AdminAudioUpload extends StatefulWidget {
  const AdminAudioUpload({required this.api, this.onUploaded, super.key});
  final ValueChanged<String>? onUploaded;
  final LearnerApi api;
  @override
  State<AdminAudioUpload> createState() => _AdminAudioUploadState();
}

class _AdminAudioUploadState extends State<AdminAudioUpload> {
  XFile? file;
  Json? result;
  static const types = {
    'wav': 'audio/wav',
    'mp3': 'audio/mpeg',
    'm4a': 'audio/mp4',
    'ogg': 'audio/ogg',
  };
  @override
  Widget build(BuildContext context) {
    final picked = file;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          onPressed: () async {
            final chosen = await openFile(
              acceptedTypeGroups: [
                XTypeGroup(label: 'Audio', extensions: types.keys.toList()),
              ],
            );
            if (mounted && chosen != null) {
              setState(() {
                file = chosen;
                result = null;
              });
            }
          },
          child: const Text('Chọn audio'),
        ),
        if (picked != null)
          OnlineAction(
            label: 'Tải audio lên',
            intent: picked.name,
            submit: (key) async {
              final mime = types[picked.name.split('.').last.toLowerCase()];
              if (mime == null) {
                throw const LearnerApiError(
                  'INVALID_FILE',
                  'Chọn WAV, MP3, M4A hoặc OGG.',
                );
              }
              final uploaded = await widget.api.upload(
                '/v1/admin/media',
                key,
                field: 'file',
                bytes: await picked.readAsBytes(),
                mime: mime,
                filename: picked.name,
                fields: {'kind': 'learning_audio'},
              );
              if (mounted) {
                setState(() => result = uploaded);
                widget.onUploaded?.call(uploaded['media_id'] as String);
              }
            },
          ),
        if (result != null) SelectableText('Mã audio: ${result!['media_id']}'),
      ],
    );
  }
}
