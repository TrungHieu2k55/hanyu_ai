import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';

import '../domain/lesson_mistake.dart';
import 'word_recall_store.dart';

class LessonMistakeStore {
  LessonMistakeStore(
    this.owner, {
    SharedPreferencesAsync? preferences,
    this.api,
  }) : _preferences = preferences ?? SharedPreferencesAsync();

  final String owner;
  late final recall = WordRecallStore(owner, api, _preferences);
  final LearnerApi? api;
  final SharedPreferencesAsync _preferences;
  static Future<void>? _pendingWrite;

  String get _prefix =>
      'hanyu.lesson_mistakes.v1.${Uri.encodeComponent(owner)}:';

  Future<List<LessonMistake>> _localMistakes() async {
    await _pendingWrite;
    final keys = (await _preferences.getKeys())
        .where((key) => key.startsWith(_prefix))
        .toSet();
    final stored = await _preferences.getAll(allowList: keys);
    return stored.values
        .whereType<String>()
        .map(
          (raw) =>
              LessonMistake.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        )
        .toList()
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

  Future<Json> _send(String kind, String key, Json payload, DateTime at) async {
    final remote = api!;
    final stamp = at.toUtc().toIso8601String();
    return remote.write(
      '/v1/study/practice-state/$kind/$key',
      const Uuid().v5(Namespace.url.value, '$owner/$kind/$key/$stamp'),
      {'payload': payload, 'at': stamp},
      method: 'PUT',
    );
  }

  Future<void> _syncMistake(LessonMistake entry) async {
    if (api == null) return;
    final hash = _hash(entry.key);
    final ack = 'hanyu.practice.ack.$owner.$hash';
    final stamp = entry.at.toUtc().toIso8601String();
    if (await _preferences.getString(ack) == stamp) return;
    final result = await _send('mistake', hash, entry.toJson(), entry.at);
    final remote = LessonMistake.fromJson(result['payload'] as Json);
    if (remote.at.isAfter(entry.at)) await _saveLocal(remote);
    await _preferences.setString(ack, remote.at.toUtc().toIso8601String());
  }

  Future<List<LessonMistake>> read() async {
    final local = await _localMistakes();
    final remote = api;
    if (remote == null) return local;
    try {
      // Upload previously unsynced records in small batches before fetching the merged book.
      for (var start = 0; start < local.length; start += 4) {
        await Future.wait(local.skip(start).take(4).map(_syncMistake));
      }
      int? offset = 0;
      final latest = {for (final item in local) item.key: item};
      while (offset != null) {
        final page = await remote.get(
          '/v1/study/practice-state/mistake',
          query: {'offset': '$offset', 'limit': '100'},
        );
        for (final row in jsonRows(page)) {
          final item = LessonMistake.fromJson(row['payload'] as Json);
          if (latest[item.key] == null ||
              item.at.isAfter(latest[item.key]!.at)) {
            latest[item.key] = item;
            await _saveLocal(item);
            await _preferences.setString(
              'hanyu.practice.ack.$owner.${_hash(item.key)}',
              item.at.toUtc().toIso8601String(),
            );
          }
        }
        offset = page['next_offset'] as int?;
      }
      return latest.values.toList()..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      // The durable local copy remains available and will be retried on the next read.
      return _localMistakes();
    }
  }

  Future<void> resolve(LessonMistake entry) async {
    final existing = (await _localMistakes())
        .where((item) => item.key == entry.key)
        .firstOrNull;
    if (existing == null || existing.resolved) return;
    await save(
      LessonMistake(
        revisionKey: existing.revisionKey,
        kind: existing.kind,
        word: existing.word,
        options: existing.options,
        chosen: existing.chosen,
        correct: existing.correct,
        at: DateTime.now().toUtc(),
        resolved: true,
      ),
    );
  }

  Future<void> save(LessonMistake entry) async {
    await _saveLocal(entry);
    if (api != null) unawaited(_syncMistake(entry).catchError((Object _) {}));
  }

  Future<void> _saveLocal(LessonMistake entry) {
    // Each word and mode owns a key, so writing one mistake cannot overwrite another.
    final key = '$_prefix${Uri.encodeComponent(entry.key)}';
    final previous = _pendingWrite;
    Future<void> persist() async {
      await previous;
      final existing = await _preferences.getString(key);
      if (existing != null) {
        final previous = LessonMistake.fromJson(jsonDecode(existing) as Json);
        if (previous.at.isAfter(entry.at)) return;
      }
      await _preferences.setString(key, jsonEncode(entry.toJson()));
    }

    final saved = persist();
    final tail = saved.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _pendingWrite = tail;
    unawaited(
      tail.whenComplete(() {
        if (identical(_pendingWrite, tail)) _pendingWrite = null;
      }),
    );
    return saved;
  }

  String _sessionKey(String identity) =>
      'hanyu.practice.session.$owner.${_hash(identity)}';

  String get _sessionPrefix => 'hanyu.practice.session.$owner.';
  String _sessionAck(String hash) => 'hanyu.practice.session-ack.$owner.$hash';

  Future<void> _syncSession(String hash, Json snapshot) async {
    if (api == null) return;
    final stamp = DateTime.parse(snapshot['at'] as String)
        .toUtc()
        .toIso8601String();
    if (await _preferences.getString(_sessionAck(hash)) == stamp) return;
    final latest = await _send(
      'session',
      hash,
      snapshot['payload'] as Json,
      DateTime.parse(stamp),
    );
    final storageKey = '$_sessionPrefix$hash';
    final previous = _pendingWrite;
    final write = () async {
      await previous;
      final raw = await _preferences.getString(storageKey);
      final local = raw == null ? null : jsonDecode(raw) as Json;
      if (local == null ||
          DateTime.parse(latest['at'] as String)
              .isAfter(DateTime.parse(local['at'] as String))) {
        await _preferences.setString(
          storageKey,
          jsonEncode({
            ...latest,
            'at': DateTime.parse(latest['at'] as String)
                .toUtc()
                .toIso8601String(),
          }),
        );
      }
      await _preferences.setString(
        _sessionAck(hash),
        DateTime.parse(latest['at'] as String).toUtc().toIso8601String(),
      );
    }();
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    await write;
  }

  Future<Iterable<String>> _sessionKeys() async =>
      (await _preferences.getKeys()).where(
        (key) =>
            key.startsWith(_sessionPrefix) &&
            key.length == _sessionPrefix.length + 64,
      );

  Future<int> pendingCount() async {
    await _pendingWrite;
    var pending = await recall.pendingCount();
    for (final mistake in await _localMistakes()) {
      final stamp = mistake.at.toUtc().toIso8601String();
      if (await _preferences.getString(
            'hanyu.practice.ack.$owner.${_hash(mistake.key)}',
          ) !=
          stamp) {
        pending++;
      }
    }
    for (final key in await _sessionKeys()) {
      final raw = await _preferences.getString(key);
      if (raw == null) continue;
      final snapshot = jsonDecode(raw) as Json;
      if (await _preferences.getString(
            _sessionAck(key.substring(_sessionPrefix.length)),
          ) !=
          DateTime.parse(snapshot['at'] as String).toUtc().toIso8601String()) {
        pending++;
      }
    }
    return pending;
  }

  Future<void> syncPending() async {
    if (api == null) return;
    await Future.wait([recall.sync(), _syncDraftsAndMistakes()]);
  }

  Future<void> _syncDraftsAndMistakes() async {
    for (final mistake in await _localMistakes()) {
      await _syncMistake(mistake);
    }
    for (final key in await _sessionKeys()) {
      final raw = await _preferences.getString(key);
      if (raw != null) {
        await _syncSession(
          key.substring(_sessionPrefix.length),
          jsonDecode(raw) as Json,
        );
      }
    }
  }

  Future<Json?> migrateLegacySession(
    String legacyIdentity,
    String identity,
  ) async {
    final marker = 'hanyu.practice.migrated.$owner.${_hash(legacyIdentity)}';
    if (await _preferences.getString(marker) != null) return null;
    final snapshot = await readSession(legacyIdentity);
    if (snapshot == null) return null;
    await saveSession(identity, snapshot);
    await _preferences.setString(marker, _hash(identity));
    return snapshot;
  }

  Future<Json?> readSession(String identity) async {
    await _pendingWrite;
    final key = _sessionKey(identity);
    final stored = await _preferences.getString(key);
    Json? local = stored == null ? null : jsonDecode(stored) as Json;
    if (api != null) {
      try {
        final result = await api!
            .get('/v1/study/practice-state/session/${_hash(identity)}')
            .timeout(const Duration(seconds: 2));
        final server = result['state'] as Json?;
        if (server != null &&
            (local == null ||
                DateTime.parse(server['at'] as String)
                    .isAfter(DateTime.parse(local['at'] as String)))) {
          local = server;
          await _preferences.setString(key, jsonEncode(server));
          await _preferences.setString(
            _sessionAck(_hash(identity)),
            DateTime.parse(server['at'] as String).toUtc().toIso8601String(),
          );
        } else if (local != null) {
          final snapshot = local;
          unawaited(
            _syncSession(_hash(identity), snapshot).catchError((Object _) {}),
          );
        }
      } catch (_) {}
    }
    return local?['payload'] as Json?;
  }

  Future<void> saveSession(String identity, Json snapshot) async {
    final at = DateTime.now().toUtc();
    final key = _sessionKey(identity);
    final previous = _pendingWrite;
    final write = () async {
      await previous;
      await _preferences.setString(
        key,
        jsonEncode({'payload': snapshot, 'at': at.toIso8601String()}),
      );
    }();
    _pendingWrite = write.then<void>((_) {}, onError: (Object _) {});
    await write;
    if (api != null) {
      unawaited(
        _syncSession(_hash(identity), {
          'payload': snapshot,
          'at': at.toIso8601String(),
        }).catchError((Object _) {}),
      );
    }
  }
}
