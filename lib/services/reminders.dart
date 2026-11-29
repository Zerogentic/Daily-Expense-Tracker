import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// "Ravi still owes you" notifications, scheduled on the phone.
/// Does nothing until [init] runs, so tests never touch the plugin.
class Reminders {
  Reminders._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Days after a request before you're reminded.
  static const afterDays = 3;

  /// Called with a person's id when their reminder is tapped.
  static void Function(int personId)? onOpen;

  /// The person whose reminder opened the app, if one did.
  static int? launchPersonId;

  static Future<void> init() async {
    try {
      tzdata.initializeTimeZones();
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );
      await _plugin.initialize(settings, onDidReceiveNotificationResponse: (r) {
        final id = int.tryParse(r.payload ?? '');
        if (id != null) onOpen?.call(id);
      });
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        launchPersonId = int.tryParse(launch?.notificationResponse?.payload ?? '');
      }
      _ready = true;
    } catch (e) {
      debugPrint('Reminders unavailable: $e');
    }
  }

  static Future<void> _askPermission() async {
    if (Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } else if (Platform.isIOS) {
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    }
  }

  static Future<void> schedule({
    required int personId,
    required String title,
    required String body,
    required DateTime at,
  }) async {
    if (!_ready) return;
    try {
      await _askPermission();
      await _plugin.zonedSchedule(
        personId,
        title,
        body,
        tz.TZDateTime.from(at.toUtc(), tz.UTC),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'payment_reminders',
            'Payment reminders',
            channelDescription: 'When a friend hasn\'t paid you back yet',
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: '$personId',
      );
    } catch (e) {
      debugPrint('Could not schedule reminder: $e');
    }
  }

  static Future<void> cancel(int personId) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(personId);
    } catch (_) {}
  }
}
