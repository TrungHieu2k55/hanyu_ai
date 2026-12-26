import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';

/// Self-practice receipts have their own durable id, independent of draft updates.
typedef WordRecallReport = ({List<Json> items, bool cached});

class WordRecallStore {
  WordRecallStore(this.owner, this.api, this.preferences);

  final String owner;
  final LearnerApi? api;
  final SharedPreferencesAsync preferences;
  static final _lesson = RegExp(
    r'^([a-z0-9][a-z0-9-]{0,63}):v([1-9][0-9]{0,9})$',
  );
  String get _prefix => 'hanyu.recall.v1.${Uri.encodeComponent(owner)}:';
  final _saving = <Future<void>>{};
  Future<void>? _sending;

  Future<void> record(
    String? lessonKey,
    String entry,
    String mode,
    String? answer,
  ) async {
    if (lessonKey == null) return;
    final match = _lesson.firstMatch(lessonKey);
    if (match == null || !Uuid.isValidUUID(fromString: entry)) return;
    final id = const Uuid().v4();
    final body = {
      'revision': int.parse(match[2]!),
      'at': DateTime.now().toUtc().toIso8601String(),
      'mode': mode,
      'answers': [
        {'entry_id': entry, 'answer': answer},
      ],
    };
    final write = preferences.setString(
      '$_prefix$id',
      jsonEncode({'lesson': match[1], 'body': body}),
    );
    _saving.add(write);
    try {
      await write;
    } finally {
      _saving.remove(write);
    }
    if (api != null) unawaited(sync().catchError((Object _) {}));
  }

  Future<Set<String>> _keys() async {
    await Future.wait(_saving.toList());
    return (await preferences.getKeys())
        .where((k) => k.startsWith(_prefix))
        .toSet();
  }

  Future<int> pendingCount() async => (await _keys()).length;

  Future<void> sync() async {
    if (api == null) return;
    // One drain per store. Newly written items are picked up on the next pass.
    while (true) {
      final running = _sending;
      if (running != null) {
        await running;
        if ((await _keys()).isEmpty) return;
        continue;
      }
      final drain = _drain();
      _sending = drain;
      try {
        await drain;
      } finally {
        _sending = null;
      }
      return;
    }
  }

  Future<void> _drain() async {
    final keys = await _keys();
    for (final key in keys) {
      final raw = await preferences.getString(key);
      if (raw == null) continue;
      final event = jsonDecode(raw) as Json;
      final body = event['body'] as Json;
      final id = key.substring(_prefix.length);
      try {
        final result = await api!.write(
          "/v1/study/vocabulary-path/${event['lesson']}/recall",
          id,
          body,
        );
        if (result['accepted'] != (body['answers'] as List).length) {
          throw const FormatException('Incomplete recall receipt');
        }
      } on LearnerApiError catch (error) {
        if (error.code != 'PATH_LESSON_UNAVAILABLE') rethrow;
        // A withdrawn revision must never be silently reassigned to its replacement.
        await preferences.setString('hanyu.recall.archived.$owner.$id', raw);
      }
      await preferences.remove(key);
    }
  }

  Future<WordRecallReport> read(String lessonKey) async {
    final match = _lesson.firstMatch(lessonKey);
    if (match == null) return (items: <Json>[], cached: true);
    final cache = 'hanyu.recall.cache.${Uri.encodeComponent(owner)}:$lessonKey';
    if (api != null) {
      try {
        await sync();
        final data = await api!.get(
          '/v1/study/vocabulary-path/${match[1]}/recall',
        );
        if (data['revision'] != int.parse(match[2]!)) {
          throw const LearnerApiError(
            'STALE_VERSION',
            'Bài học đã có phiên bản mới.',
          );
        }
        await preferences.setString(cache, jsonEncode(data['items']));
        return (items: (data['items'] as List).cast<Json>(), cached: false);
      } catch (_) {
        if (await preferences.getString(cache) == null) rethrow;
      }
    }
    final raw = await preferences.getString(cache);
    return (
      items: raw == null ? <Json>[] : (jsonDecode(raw) as List).cast<Json>(),
      cached: true,
    );
  }
}
