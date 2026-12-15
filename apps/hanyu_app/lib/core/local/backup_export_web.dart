import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

Future<bool> saveArchiveFile(
  Uint8List bytes, {
  String name = 'hanyu-local-backup.zip',
}) async {
  await XFile.fromData(
    bytes,
    mimeType: 'application/zip',
    name: name,
  ).saveTo(name);
  return true;
}
