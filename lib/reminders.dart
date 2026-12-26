import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const _reminderId = 701;
const _monthlyAiNotificationId = 702;
tz.TZDateTime nextDailyReminder(tz.TZDateTime now, int minuteOfDay) {
  if (minuteOfDay < 0 || minuteOfDay >= 1440) {
    throw ArgumentError('invalid time');
  }
  final h = minuteOfDay ~/ 60, m = minuteOfDay % 60;
  var next = tz.TZDateTime(now.location, now.year, now.month, now.day, h, m);
  if (!next.isAfter(now)) {
    next = tz.TZDateTime(now.location, now.year, now.month, now.day + 1, h, m);
  }
  return next;
}

tz.Location resolveTimeZoneLocation(String identifier, {DateTime? now}) {
  try {
    return tz.getLocation(identifier);
  } on tz.LocationNotFoundException {
    final targetOffset = (now ?? DateTime.now()).timeZoneOffset;
    for (final location in tz.timeZoneDatabase.locations.values) {
      if (location.currentTimeZone.offset == targetOffset) return location;
    }
    return tz.UTC;
  }
}

class ReminderService {
  final _plugin = FlutterLocalNotificationsPlugin();

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _initPluginOnly() async {
    if (!isSupported) {
      throw UnsupportedError('目前仅支持 Android 与 iOS');
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
  }

  Future<void> _init() async {
    if (!isSupported) {
      throw UnsupportedError('目前仅支持 Android 与 iOS');
    }
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(resolveTimeZoneLocation(info.identifier));
    } catch (_) {
      tz.setLocalLocation(resolveTimeZoneLocation(DateTime.now().timeZoneName));
    }
    await _initPluginOnly();
  }

  Future<bool> _requestPermission() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final granted = await android?.requestNotificationsPermission();
      return granted != false;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final granted = await ios?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted != false;
    }
    return false;
  }

  Future<bool> enable(int minuteOfDay) async {
    await _init();
    if (!await _requestPermission()) return false;
    await _plugin.zonedSchedule(
      id: _reminderId,
      title: 'FreeMyFinance',
      body: '记得记录今天的收支。',
      scheduledDate: nextDailyReminder(
        tz.TZDateTime.now(tz.local),
        minuteOfDay,
      ),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_reminder',
          '记账提醒',
          channelDescription: '每天提醒记录收支',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('daily_reminder_minutes', minuteOfDay);
    await prefs.setBool('daily_reminder_enabled', true);
    return true;
  }

  Future<void> disable() async {
    try {
      await _initPluginOnly();
      await _plugin.cancel(id: _reminderId);
    } catch (_) {
      // Even if plugin/timezone init fails on a device, still persist disabled state.
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('daily_reminder_enabled', false);
  }

  Future<void> showMonthlyAnalysisNotification({
    required String title,
    required String body,
  }) async {
    if (!isSupported) return;
    try {
      await _init();
      if (!await _requestPermission()) return;
      await _plugin.show(
        id: _monthlyAiNotificationId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'monthly_ai_analysis',
            '月度 AI 账单分析',
            channelDescription: '每月 30 号自动运行账单分析并推送结果通知',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            styleInformation: BigTextStyleInformation(''),
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );
    } catch (_) {
      // Never block app flow if notification permission or plugin is unavailable.
    }
  }
}
