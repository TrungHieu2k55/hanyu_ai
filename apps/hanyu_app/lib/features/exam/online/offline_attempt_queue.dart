import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/learner_api.dart';

class QueuedStudyAttempt {
  const QueuedStudyAttempt(this.id, this.lesson, this.body, {this.title});

  final String? title;

  final String id;
  final String lesson;
  final Json body;

  factory QueuedStudyAttempt.decode(String value) {
    final data = jsonDecode(value) as Json;
    return QueuedStudyAttempt(
      data['key'] as String,
      data['lesson'] as String,
      data['body'] as Json,
      title: data['title'] as String?,
    );
  }

  String encode() =>
      jsonEncode({'key': id, 'lesson': lesson, 'body': body, 'title': title});
}

class RejectedStudyAttempt {
  const RejectedStudyAttempt(this.attempt, this.reason);

  final QueuedStudyAttempt attempt;
  final String reason;
}

class SyncedStudyAttempt {
  const SyncedStudyAttempt(this.attempt, this.response, this.syncedAt);
  final QueuedStudyAttempt attempt;
  final Json response;
  final DateTime syncedAt;

  factory SyncedStudyAttempt.decode(String value) {
    final row = jsonDecode(value) as Json;
    return SyncedStudyAttempt(
      QueuedStudyAttempt.decode(row['attempt'] as String),
      row['response'] as Json,
      DateTime.parse(row['synced_at'] as String),
    );
  }

  String encode() => jsonEncode({
    'attempt': attempt.encode(),
    'response': response,
    'synced_at': syncedAt.toIso8601String(),
  });
}

class OfflineAttemptQueue {
  OfflineAttemptQueue(this._storage, String userId)
    : _legacyKey = 'hanyu.online.$userId.attempts';

  final SharedPreferencesAsync _storage;
  final String _legacyKey;
  String get _itemPrefix => '$_legacyKey.item.';
  String get _resultPrefix => '$_legacyKey.result.';
  String _ackKey(String id) => '$_legacyKey.ack.$id';
  String _rejectionKey(String id) => '$_legacyKey.rejected.$id';

  Future<void> enqueue(QueuedStudyAttempt attempt) =>
      _storage.setString('$_itemPrefix${attempt.id}', attempt.encode());

  Future<List<QueuedStudyAttempt>> pending() async => [
    for (final attempt in await _remaining())
      if (await _storage.getString(_rejectionKey(attempt.id)) == null) attempt,
  ];

  Future<List<RejectedStudyAttempt>> rejected() async => [
    for (final attempt in await _remaining())
      if (await _storage.getString(_rejectionKey(attempt.id))
          case final String reason)
        RejectedStudyAttempt(attempt, reason),
  ];

  Future<List<SyncedStudyAttempt>> results() async {
    final results = <SyncedStudyAttempt>[];
    for (final key in await _storage.getKeys()) {
      if (!key.startsWith(_resultPrefix)) continue;
      final value = await _storage.getString(key);
      if (value != null) results.add(SyncedStudyAttempt.decode(value));
    }
    return results..sort((a, b) => b.syncedAt.compareTo(a.syncedAt));
  }

  Future<void> sync(Future<Json> Function(QueuedStudyAttempt) send) async {
    for (final attempt in await pending()) {
      final key = '$_resultPrefix${attempt.id}';
      if (await _storage.getString(key) != null) {
        await acknowledge(attempt.id);
        continue;
      }
      final Json response;
      try {
        response = await send(attempt);
      } on LearnerApiError catch (error) {
        const rejectedCodes = {
          'INVALID_INPUT',
          'NOT_FOUND',
          'RESOURCE_GONE',
          'IDEMPOTENCY_CONFLICT',
        };
        if (error.retryable || !rejectedCodes.contains(error.code)) rethrow;
        await _storage.setString(_rejectionKey(attempt.id), error.message);
        continue;
      }
      // Save the receipt first, so an interrupted cleanup can resume locally.
      final result = SyncedStudyAttempt(
        attempt,
        response,
        DateTime.now().toUtc(),
      );
      await _storage.setString(key, result.encode());
      await acknowledge(attempt.id);
    }
  }

  Future<List<QueuedStudyAttempt>> _remaining() async {
    final attempts = <String, QueuedStudyAttempt>{};
    for (final row in await _legacy()) {
      if (await _storage.getString(_ackKey(row.id)) == null) {
        attempts[row.id] = row;
      }
    }
    final paths =
        (await _storage.getKeys())
            .where((key) => key.startsWith(_itemPrefix))
            .toList()
          ..sort();
    for (final path in paths) {
      final encoded = await _storage.getString(path);
      if (encoded != null) {
        final attempt = QueuedStudyAttempt.decode(encoded);
        attempts[attempt.id] = attempt;
      }
    }
    return attempts.values.toList();
  }

  Future<List<QueuedStudyAttempt>> _legacy() async =>
      (await _storage.getStringList(_legacyKey) ?? [])
          .map(QueuedStudyAttempt.decode)
          .toList();

  Future<void> acknowledge(String id) async {
    // Older builds used a single list. Leave it immutable during sync and
    // acknowledge each legacy row separately, just like newly queued rows.
    final legacy = await _legacy();
    if (legacy.any((attempt) => attempt.id == id)) {
      await _storage.setString(_ackKey(id), 'sent');
      var allSent = true;
      for (final attempt in legacy) {
        if (await _storage.getString(_ackKey(attempt.id)) == null) {
          allSent = false;
          break;
        }
      }
      if (allSent) await _storage.remove(_legacyKey);
    }
    await _storage.remove('$_itemPrefix$id');
    await _storage.remove(_rejectionKey(id));
  }
}
