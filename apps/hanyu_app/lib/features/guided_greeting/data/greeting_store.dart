import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/greeting_progress.dart';
import 'greeting_content.dart';

class GreetingStore {
  GreetingStore({
    this.account,
    SharedPreferencesAsync? preferences,
    GuidedLesson? lesson,
  }) : _providedPreferences = preferences,
       lesson = lesson ?? greetingLesson;

  final String? account;
  final GuidedLesson lesson;
  final SharedPreferencesAsync? _providedPreferences;
  late final _preferences = _providedPreferences ?? SharedPreferencesAsync();

  // The original greeting key also stores progress from older dev builds.
  String get key =>
      'hanyu.guided.${lesson.id}.v1.${account == null ? 'local' : 'account.${Uri.encodeComponent(account!)}'}';

  GreetingStore forLesson(GuidedLesson next) => next == lesson
      ? this
      : GreetingStore(
          account: account,
          preferences: _preferences,
          lesson: next,
        );

  Future<GreetingProgress?> load() async {
    final raw = await _preferences.getString(key);
    return raw == null ? null : GreetingProgress.decode(raw, lesson: lesson);
  }

  /// Shared by all guided lessons of this account on this device.
  String get _finishedDayKey =>
      'hanyu.guided.finished-day.v1.${account == null ? 'local' : 'account.${Uri.encodeComponent(account!)}'}';

  static String _today() => DateTime.now().toIso8601String().split('T').first;

  Future<bool> finishedLessonToday() async =>
      await _preferences.getString(_finishedDayKey) == _today();

  Future<void> save(GreetingProgress progress) async {
    if (progress.step == GreetingStep.summary &&
        (await load())?.step != GreetingStep.summary) {
      await _preferences.setString(_finishedDayKey, _today());
    }
    await _preferences.setString(key, jsonEncode(progress));
  }
}
