import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/network/learner_api.dart';

class LearnerReminderNotifications {
  LearnerReminderNotifications._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<bool?>? _initialization;
  static const _baseId = 7100;
  static bool get supported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => true,
        _ => false,
      };

  static Future<bool?> _init() => _initialization ??= _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_hanyu_reminder'),
      iOS: IOSInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
  );

  // One change at a time, so signing out cannot interleave with a restore.
  static Future<void>? _last;
  static int _changes = 0;

  /// Futures kept from one widget test never finish in the next.
  @visibleForTesting
  static void reset() {
    _initialization = null;
    _last = null;
  }

  static Future<T> _next<T>(Future<T> Function() change) {
    _changes++;
    final result = _last?.then((_) => change()) ?? change();
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Whether this phone refuses notifications. Never asks the learner.
  static Future<bool> blocked() async {
    if (!supported) return false;
    try {
      await _init();
      return await _allowed() == false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool?> _allowed() async => switch (defaultTargetPlatform) {
    TargetPlatform.android =>
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled(),
    TargetPlatform.iOS =>
      (await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.checkPermissions())
          ?.isEnabled,
    _ => false,
  };

  /// Puts the account's saved plan back on this phone after signing in or
  /// reinstalling. Stays quiet: the permission is asked for on saving only.
  static Future<void> restore(Future<Json> Function() load) async {
    if (!supported) return;
    try {
      await _init();
      if (await _allowed() != true) return;
      final before = _changes;
      final reminder = await load();
      // A save or sign-out during the request is newer than this answer.
      if (before != _changes) return;
      await _next(() async {
        await _cancel();
        if (reminder['enabled'] == true) await _schedule(reminder);
      });
    } catch (_) {
      // The plan stays in the account and can be saved again.
    }
  }

  static Future<void> clear() async {
    if (supported) await _next(_cancel);
  }

  static Future<void> _cancel() async {
    await _init();
    for (var day = 1; day <= 7; day++) {
      await _plugin.cancel(id: _baseId + day);
    }
  }

  static Future<String> apply(Json reminder) => _next(() => _apply(reminder));

  static Future<String> _apply(Json reminder) async {
    if (!supported) {
      return 'Đã lưu lịch vào tài khoản. Mở app trên điện thoại để bật thông báo.';
    }
    try {
      await _cancel();
      if (reminder['enabled'] != true) {
        return 'Đã tắt nhắc học trên điện thoại.';
      }
      final granted = switch (defaultTargetPlatform) {
        TargetPlatform.android =>
          await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission(),
        TargetPlatform.iOS =>
          await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: false, sound: true),
        _ => false,
      };
      if (granted == false) {
        return 'Đã lưu lịch. Cho phép thông báo trong cài đặt điện thoại để nhận lời nhắc.';
      }
      await _schedule(reminder);
      return 'Đã đặt thông báo nhắc học trên điện thoại.';
    } catch (_) {
      return 'Đã lưu lịch vào tài khoản. Chưa đặt được thông báo trên điện thoại.';
    }
  }

  static Future<void> _schedule(Json reminder) async {
    tz_data.initializeTimeZones();
    final location = tz.getLocation(reminder['timezone'] as String);
    final now = tz.TZDateTime.now(location);
    final time = (reminder['local_time'] as String).split(':');
    for (final weekday in (reminder['weekdays'] as List).cast<int>().toSet()) {
      final days = (weekday - now.weekday + 7) % 7;
      tz.TZDateTime next(int offset) => tz.TZDateTime(
        location,
        now.year,
        now.month,
        now.day + offset,
        int.parse(time[0]),
        int.parse(time[1]),
      );
      final schedule = next(days);
      await _plugin.zonedSchedule(
        id: _baseId + weekday,
        title: 'Hanyu AI',
        body: 'Đến giờ học tiếng Trung.',
        scheduledDate: schedule.isAfter(now) ? schedule : next(days + 7),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'hanyu_study',
            'Nhắc học tiếng Trung',
          ),
          iOS: DarwinNotificationDetails(),
        ),
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
