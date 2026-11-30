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

  /// Called when the daily review reminder is tapped.
  static void Function()? onReview;

  /// The daily review reminder opened the app.
  static bool launchReview = false;

  static const _reviewId = 900001;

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
      _useLocalTimeZone();
      await _plugin.initialize(settings, onDidReceiveNotificationResponse: (r) {
        if (r.payload == 'review') {
          onReview?.call();
          return;
        }
        final id = int.tryParse(r.payload ?? '');
        if (id != null) onOpen?.call(id);
      });
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        final payload = launch?.notificationResponse?.payload ?? '';
        launchReview = payload == 'review';
        launchPersonId = int.tryParse(payload);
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

  /// Picks a time zone with the phone's current offset (India: Asia/Kolkata),
  /// so "9 pm" means 9 pm on the phone.
  static void _useLocalTimeZone() {
    try {
      final offset = DateTime.now().timeZoneOffset;
      final loc = offset == const Duration(hours: 5, minutes: 30)
          ? tz.getLocation('Asia/Kolkata')
          : tz.timeZoneDatabase.locations.values
              .firstWhere((l) => l.currentTimeZone.offset == offset.inMilliseconds, orElse: () => tz.UTC);
      tz.setLocalLocation(loc);
    } catch (_) {}
  }

  /// Every day at 9 pm: "Take 30 seconds to review today's spends."
  static Future<void> scheduleDailyReview({bool ask = true}) async {
    if (!_ready) return;
    try {
      if (ask) await _askPermission();
      final now = tz.TZDateTime.now(tz.local);
      var at = tz.TZDateTime(tz.local, now.year, now.month, now.day, 21);
      if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
      await _plugin.zonedSchedule(
        _reviewId,
        'How did today go?',
        'Take 30 seconds to mark today\'s spends as Need, Want or Regret.',
        at,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'daily_review',
            'Daily review',
            channelDescription: 'A nightly nudge to review the day\'s spends',
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: 'review',
      );
    } catch (e) {
      debugPrint('Could not schedule the daily review: $e');
    }
  }

  static Future<void> cancelDailyReview() => cancel(_reviewId);

  static Future<void> cancel(int personId) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(personId);
    } catch (_) {}
  }
}
