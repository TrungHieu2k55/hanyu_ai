import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/lesson_mistake.dart';

class LessonMistakeStore {
  LessonMistakeStore(this.owner, {SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  final String owner;
  final SharedPreferencesAsync _preferences;
  static Future<void>? _pendingWrite;

  String get _prefix =>
      'hanyu.lesson_mistakes.v1.${Uri.encodeComponent(owner)}:';

  Future<List<LessonMistake>> read() async {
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

  Future<void> save(LessonMistake entry) {
    // Each word and mode owns a key, so writing one mistake cannot overwrite another.
    final key = '$_prefix${Uri.encodeComponent(entry.key)}';
    final previous = _pendingWrite;
    Future<void> persist() async {
      await previous;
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
}
