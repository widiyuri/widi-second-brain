import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_state.dart';
import 'db.dart';

/// Local reminders only (no server). Android may delay them a little because
/// they use inexact alarms, which need no special permission.
class Reminders {
  Reminders._();
  static final instance = Reminders._();
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    if (_ready || !(Platform.isAndroid || Platform.isMacOS)) return;
    tzdata.initializeTimeZones();
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          macOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
      );
      _ready = true;
    } catch (_) {}
  }

  Future<bool> requestPermission() async {
    await init();
    if (!_ready) return false;
    if (Platform.isAndroid) {
      return await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission() ?? false;
    }
    return await _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true) ?? false;
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('wsb_reminders', 'Pengingat', channelDescription: 'Deadline, follow-up, dan review', importance: Importance.high),
    macOS: DarwinNotificationDetails(),
  );

  int _idFor(String key) => key.hashCode & 0x7fffffff;

  Future<void> _at(String key, DateTime when, String title, String body, {DateTimeComponents? repeat}) async {
    if (repeat == null && when.isBefore(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id: _idFor(key),
      scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
      matchDateTimeComponents: repeat,
    );
  }

  /// Rebuilds every scheduled reminder from the database.
  Future<int> rescheduleAll(AppDb db) async {
    await init();
    if (!_ready) return 0;
    final p = Prefs(db);
    if (!p.flag('reminders_on', true)) {
      await _plugin.cancelAll();
      return 0;
    }
    await _plugin.cancelAll();
    var n = 0;
    final now = DateTime.now();
    final hour = p.integer('reminder_hour', 8);
    DateTime morningOf(DateTime d) => DateTime(d.year, d.month, d.day, hour);
    final tasks = db.list(
      'tasks',
      where: "status != 'done' AND remind = 1 AND due_date IS NOT NULL AND due_date >= ?",
      args: [DateTime(now.year, now.month, now.day).millisecondsSinceEpoch],
      orderBy: 'due_date',
      limit: 80,
    );
    for (final t in tasks) {
      await _at('task:${t['id']}', morningOf(t.date('due_date')!), 'Tenggat hari ini', t.s('title'));
      n++;
    }
    for (final pr in db.list('projects', where: "deadline IS NOT NULL AND status NOT IN ('selesai','dibatalkan')", orderBy: 'deadline', limit: 30)) {
      final d = pr.date('deadline')!;
      await _at('project:${pr['id']}', morningOf(d), 'Deadline proyek hari ini', pr.s('title'));
      await _at('project3:${pr['id']}', morningOf(d.subtract(const Duration(days: 3))), 'Deadline proyek 3 hari lagi', pr.s('title'));
      n += 2;
    }
    if (p.flag('daily_plan', true)) {
      await _at(
        'daily',
        DateTime(now.year, now.month, now.day, 7, 30),
        'Rencana hari ini',
        'Lihat prioritas dan tugas hari ini di Widi Second Brain.',
        repeat: DateTimeComponents.time,
      );
      n++;
    }
    if (p.flag('weekly_review', true)) {
      var sunday = DateTime(now.year, now.month, now.day, 19);
      while (sunday.weekday != DateTime.sunday) {
        sunday = sunday.add(const Duration(days: 1));
      }
      await _at('weekly', sunday, 'Weekly review', 'Waktunya meninjau proyek, target, dan ide minggu ini.', repeat: DateTimeComponents.dayOfWeekAndTime);
      n++;
    }
    // Ideas left untouched for 14 days.
    final stale = db.count(
      'ideas',
      where: "status IN ('baru','dikembangkan') AND updated_at < ?",
      args: [now.subtract(const Duration(days: 14)).millisecondsSinceEpoch],
    );
    if (stale > 0 && p.flag('stale_ideas', true)) {
      await _at('stale', DateTime(now.year, now.month, now.day + 1, hour + 2), 'Ide menunggu', '$stale ide belum disentuh 2 minggu. Kembangkan atau arsipkan.');
      n++;
    }
    return n;
  }
}
