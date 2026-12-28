import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import '../../../core/files/local_file_handoff.dart';
import '../../../core/files/local_file_transfer_platform.dart' show handoffFile;
import 'admin_sheet.dart';

/// Lets the admin choose an Excel or CSV file. Null when nothing was chosen.
Future<(Uint8List, String)?> pickAdminSheet() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Excel / CSV',
        extensions: ['xlsx', 'csv'],
        mimeTypes: [adminSheetMime, 'text/csv'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > adminSheetMaxBytes) {
    throw const AdminSheetException('Tệp lớn hơn 5 MB.');
  }
  return (await file.readAsBytes(), file.name);
}

/// Hands a template to the browser or device. False when that is impossible.
Future<bool> saveAdminTemplate(Uint8List bytes, String filename) async {
  try {
    return await handoffFile(bytes, filename, adminSheetMime) !=
        FileHandoff.unavailable;
  } catch (_) {
    return false;
  }
}
