import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:doanchuyennganh2/core/local/backup_export.dart';
import 'package:doanchuyennganh2/core/theme/app_theme.dart';
import 'package:doanchuyennganh2/shared/handwriting_ink.dart';
import 'package:doanchuyennganh2/shared/widgets/handwriting_pad.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const writer = String.fromEnvironment('CANVAS_WRITER');
const split = String.fromEnvironment('CANVAS_SPLIT');
const characters = String.fromEnvironment(
  'CANVAS_CHARS',
  defaultValue: '人入八大太犬木本日目未末',
);
const rounds = 2;

void main() => runApp(
  MaterialApp(
    theme: AppTheme.learner,
    darkTheme: AppTheme.learnerDark,
    home: const _Capture(),
  ),
);

class _Capture extends StatefulWidget {
  const _Capture();

  @override
  State<_Capture> createState() => _CaptureState();
}

class _CaptureState extends State<_Capture> {
  final strokes = <List<Offset>>[];
  final archive = Archive();
  final hashes = <String>{};
  final rows = <String>[
    'relative_path,sha256,character,writer_id,split,device,kind',
  ];
  late final labels = characters.runes.map(String.fromCharCode).toList();
  bool busy = false;
  bool drawing = false;

  String? get device => switch ((kIsWeb, defaultTargetPlatform)) {
    (true, _) => 'web',
    (_, TargetPlatform.android) => 'android',
    (_, TargetPlatform.iOS) => 'ios',
    _ => null,
  };

  bool get configured =>
      RegExp(r'^[a-zA-Z0-9_-]{2,40}$').hasMatch(writer) &&
      const {'train', 'validation', 'test'}.contains(split) &&
      RegExp(r'^[\u3400-\u4dbf\u4e00-\u9fff]+$').hasMatch(characters) &&
      device != null;

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> saveSample() async {
    if (busy || drawing || strokes.isEmpty) return;
    setState(() => busy = true);
    try {
      final bytes = Uint8List.fromList(await encodeInk(strokes));
      if (!mounted) return;
      final hash = sha256.convert(bytes).toString();
      if (!hashes.add(hash)) {
        message('Mẫu trùng. Viết lại chữ này để lưu.');
        return;
      }
      final path = 'images/${rows.length}.png';
      final character = labels[(rows.length - 1) % labels.length];
      archive.addFile(ArchiveFile.bytes(path, bytes));
      rows.add('$path,$hash,$character,$writer,$split,$device,human');
      strokes.clear();
    } catch (_) {
      if (mounted) message('Chưa ghi được mẫu. Thử lại.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> exportSamples() async {
    if (busy || drawing || rows.length == 1) return;
    setState(() => busy = true);
    try {
      final csv = utf8.encode('${rows.join('\n')}\n');
      final export = Archive();
      for (final file in archive.files) {
        export.addFile(file);
      }
      export.addFile(ArchiveFile.bytes('canvas.csv', csv));
      final bytes = ZipEncoder().encodeBytes(export);
      await saveArchiveFile(bytes, name: 'hanyu-canvas-$writer.zip');
    } catch (_) {
      if (mounted) message('Chưa xuất được ZIP. Các mẫu vẫn còn trên màn.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = rows.length - 1;
    final finished = count >= labels.length * rounds;
    return Scaffold(
      appBar: AppBar(title: const Text('Thu mẫu chữ viết')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 416),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!configured)
                    const Text(
                      'Cần mã người viết, nhóm dữ liệu và Android, iPhone hoặc Web.',
                    )
                  else ...[
                    Text('Mẫu $count/${labels.length * rounds} · $device'),
                    const SizedBox(height: 8),
                    Text(
                      finished
                          ? 'Đã viết xong bộ mẫu'
                          : 'Viết chữ ${labels[count % labels.length]}',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Mẫu chỉ lưu trong phiên này. Xuất ZIP trước khi đóng màn.',
                    ),
                    const SizedBox(height: 16),
                    if (!finished) ...[
                      HandwritingPad(
                        strokes: strokes,
                        enabled: !busy,
                        onStart: (point) => setState(() {
                          drawing = true;
                          strokes.add([point]);
                        }),
                        onUpdate: (point) =>
                            setState(() => strokes.last.add(point)),
                        onEnd: () => setState(() => drawing = false),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: busy || drawing || strokes.isEmpty
                            ? null
                            : () => setState(strokes.clear),
                        child: const Text('Xóa bảng'),
                      ),
                      FilledButton(
                        onPressed: busy || drawing || strokes.isEmpty
                            ? null
                            : saveSample,
                        child: const Text('Lưu mẫu'),
                      ),
                    ],
                    OutlinedButton(
                      onPressed: busy || drawing || count == 0
                          ? null
                          : exportSamples,
                      child: const Text('Xuất ZIP mẫu đã lưu'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
