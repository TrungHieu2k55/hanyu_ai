import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'local_file_handoff.dart';

Future<FileHandoff> handoffJson(Uint8List bytes, String name) =>
    handoffFile(bytes, name, 'application/json');

Future<FileHandoff> handoffFile(
  Uint8List bytes,
  String name,
  String mime,
) async {
  await XFile.fromData(bytes, mimeType: mime, name: name).saveTo(name);
  return FileHandoff.handedOff;
}
