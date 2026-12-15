import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppearanceController extends ValueNotifier<ThemeMode> {
  AppearanceController._(this._storage, super.value);

  static const _key = 'hanyu.appearance.v1';
  final SharedPreferencesAsync _storage;

  static Future<AppearanceController> restore({
    SharedPreferencesAsync? storage,
  }) async {
    final preferences = storage ?? SharedPreferencesAsync();
    String? saved;
    try {
      saved = await preferences.getString(_key);
    } catch (_) {
      // The learner can still use the system theme if preferences are unavailable.
    }
    return AppearanceController._(
      preferences,
      ThemeMode.values.asNameMap()[saved] ?? ThemeMode.system,
    );
  }

  Future<void> select(ThemeMode mode) async {
    if (mode == value) return;
    await _storage.setString(_key, mode.name);
    value = mode;
  }
}

class AppAppearance extends InheritedNotifier<AppearanceController> {
  const AppAppearance({
    required AppearanceController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static AppearanceController? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppAppearance>()?.notifier;

  static ThemeMode modeOf(BuildContext context) =>
      of(context)?.value ?? ThemeMode.system;
}
