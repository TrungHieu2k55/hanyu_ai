import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/learner_api.dart';
import '../domain/path_models.dart';

Object? _canonical(Object? value) {
  if (value is Map<String, dynamic>) {
    final keys = value.keys.toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

class VocabularyOfflineStore {
  VocabularyOfflineStore({
    required this.owner,
    required this.api,
    SharedPreferencesAsync? preferences,
  }) : _prefs = preferences ?? SharedPreferencesAsync();
  final String owner;
  final LearnerApi api;
  final SharedPreferencesAsync _prefs;
  String _key(int level) =>
      'hanyu.vocabulary.packs.${Uri.encodeComponent(owner)}.$level';

  List<PathLesson> _validate(Json pack, int level) {
    if (pack['format_version'] != 1 || pack['level'] != level) {
      throw const FormatException('Unsupported pack');
    }
    final items = pack['items'] as List;
    final digest = sha256
        .convert(utf8.encode(jsonEncode(_canonical(items))))
        .toString();
    if (digest != pack['version']) {
      throw const FormatException('Invalid pack checksum');
    }
    return items.cast<Json>().map(PathLesson.fromJson).toList();
  }

  Future<List<PathLesson>> download(int level) async {
    final pack = await api.get('/v1/study/vocabulary-packs/$level');
    final lessons = _validate(pack, level);
    final assets = <String, Json>{};
    final ids = {
      for (final lesson in lessons)
        for (final word in lesson.words)
          if (word.illustration?['media_id'] case final String id) id,
    };
    var size = 0;
    for (final id in ids) {
      final asset = await api.get('/v1/learning-images/$id/offline');
      size += _assetBytes(asset).length;
      if (size > 3 * 1024 * 1024) {
        throw const LearnerApiError(
          'PACK_TOO_LARGE',
          'Ảnh trong gói quá lớn để lưu trên thiết bị.',
        );
      }
      assets[id] = asset;
    }
    // Commit only after all content and image checks succeed so a retry preserves the old pack.
    await _prefs.setString(
      _key(level),
      jsonEncode({...pack, 'offline_assets': assets}),
    );
    return lessons;
  }

  Future<List<PathLesson>> read(int level) async {
    final raw = await _prefs.getString(_key(level));
    if (raw == null) return [];
    return _validate(jsonDecode(raw) as Json, level);
  }

  Uint8List _assetBytes(Json asset) {
    final bytes = base64Decode(asset['data'] as String);
    if (asset['mime'] != 'image/webp' ||
        sha256.convert(bytes).toString() != asset['sha256']) {
      throw const FormatException('Invalid offline image checksum');
    }
    return bytes;
  }

  Future<Map<String, Uint8List>> readImages(int level) async {
    final raw = await _prefs.getString(_key(level));
    if (raw == null) return {};
    final pack = jsonDecode(raw) as Json;
    _validate(pack, level);
    final assets = pack['offline_assets'] as Json? ?? {};
    return {
      for (final entry in assets.entries)
        entry.key: _assetBytes(entry.value as Json),
    };
  }

  Future<void> remove(int level) => _prefs.remove(_key(level));
}
