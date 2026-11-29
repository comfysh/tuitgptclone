import 'dart:io';
import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../core/settings.dart';
import '../core/storage.dart';
import '../lms/lms_client.dart';
import 'notifier.dart';
import 'session_renewal.dart';

/// Keeps the LMS session alive while the phone sleeps.
///
/// LMS ends a session after 2 hours without a request. The background check
/// (WorkManager) runs only with notifications on, and Android postpones it
/// for hours in deep sleep, so overnight the session used to end and the app
/// had to sign in again. This alarm wakes the app every 30 minutes, also in
/// deep sleep (allow-while-idle, no exact-alarm permission needed), and sends
/// one small request with the saved session, which keeps it alive. If LMS
/// says it ended anyway, it is renewed silently right away.
///
/// Runs while you are signed in with "Sign in automatically" on.
class SessionKeepAlive {
  SessionKeepAlive._();

  static const _alarmId = 47110;
  static const every = Duration(minutes: 30);
  static bool _ready = false;

  static Future<void> init() async {
    if (!Platform.isAndroid || _ready) return;
    try {
      _ready = await AndroidAlarmManager.initialize();
    } catch (_) {}
  }

  /// Plans the next keep-alive, or cancels it when signed out or turned off.
  static Future<void> configure(Settings settings, {required bool signedIn}) async {
    if (!Platform.isAndroid) return;
    await init();
    if (!_ready) return;
    try {
      if (!signedIn || !settings.autoLogin || !settings.backgroundLogin) {
        await AndroidAlarmManager.cancel(_alarmId);
        return;
      }
      await AndroidAlarmManager.oneShot(
        every,
        _alarmId,
        keepAliveCallback,
        allowWhileIdle: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
    } catch (_) {}
  }
}

/// The alarm: runs in its own isolate, with no app window.
@pragma('vm:entry-point')
Future<void> keepAliveCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  var signedIn = true;
  Settings? settings;
  try {
    await initializeDateFormatting();
    settings = await Settings.load(reload: true);
    final storage = await AppStorage.instance();
    final client = LmsClient(storage.cookieDir);
    signedIn = await client.hasSession();
    if (signedIn) {
      final result = await keepSessionAlive(client, settings, storage, where: 'alarm');
      if (result == KeepAliveResult.ended) await Notifier.notifySessionExpired(settings, storage);
    }
  } catch (_) {
  } finally {
    // The next one (one-shot alarms are chained: Android allows
    // allow-while-idle alarms only one at a time, not repeating).
    if (settings != null) await SessionKeepAlive.configure(settings, signedIn: signedIn);
  }
}

enum KeepAliveResult { alive, renewed, ended, offline }

/// One keep-alive request; renews silently when LMS says the session ended.
Future<KeepAliveResult> keepSessionAlive(LmsClient client, Settings settings, AppStorage storage, {required String where}) async {
  bool alive;
  try {
    // Your current semester's course list (small): a request LMS answers normally.
    alive = await client.isSignedIn(semesterId: (await storage.loadSnapshot())?.semesterId);
  } catch (_) {
    return KeepAliveResult.offline; // no network: says nothing about the session
  }
  if (alive) {
    await SessionLog.alive(storage);
    return KeepAliveResult.alive;
  }
  await SessionLog.add(storage, 'ended', where);
  return await renewLmsSession(client, settings, storage, where: where) ? KeepAliveResult.renewed : KeepAliveResult.ended;
}
