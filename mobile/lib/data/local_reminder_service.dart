import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../domain/training_cycle.dart';

class LocalReminderService {
  LocalReminderService._();

  static final LocalReminderService instance = LocalReminderService._();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (kIsWeb) return;
    if (_initialized) return;
    tz_data.initializeTimeZones();
    final localTimeZone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(localTimeZone.identifier));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _initialized = true;
  }

  Future<void> apply(CycleEntry entry) async {
    if (kIsWeb) return;
    await cancel(entry.id);
    final reminderTime = entry.reminderTime;
    if (reminderTime == null) return;

    final androidPermission = await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    final iosPermission = await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    if (androidPermission == false || iosPermission == false) return;

    final timeParts = reminderTime.split(':');
    final scheduledDate = tz.TZDateTime(
      tz.local,
      entry.scheduledDate.year,
      entry.scheduledDate.month,
      entry.scheduledDate.day,
      int.parse(timeParts[0]),
      int.parse(timeParts[1]),
    );
    if (!scheduledDate.isAfter(tz.TZDateTime.now(tz.local))) return;

    await _plugin.zonedSchedule(
      id: _notificationId(entry.id),
      title: 'GymHelper',
      body: entry.reminderMessage,
      scheduledDate: scheduledDate,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'training_reminders',
          'Training reminders',
          channelDescription: 'Reminders for scheduled training plans',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: entry.id,
    );
  }

  Future<void> cancel(String entryId) async {
    if (kIsWeb) return;
    await _plugin.cancel(id: _notificationId(entryId));
  }

  int _notificationId(String id) =>
      int.parse(id.replaceAll('-', '').substring(0, 7), radix: 16);
}
