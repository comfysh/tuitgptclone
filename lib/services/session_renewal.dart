import 'dart:io' show Cookie;

import '../core/settings.dart';
import '../core/storage.dart';
import '../lms/lms_client.dart';
import 'background_login.dart';
import 'server_link.dart';

/// LMS said the session is over: get a working one without asking the user.
///
/// 0. A newer session saved on this device by the app's other half.
/// 1. The session your TuitMate server keeps alive, if connected, checked
///    against LMS before it is trusted (the server may not have noticed yet
///    that the same session ended).
/// 2. Otherwise a silent sign-in with the saved login and password, and the
///    new session is handed to the server.
///
/// [where] (app, background, alarm) goes into the session history.
/// True when [client] holds a session LMS accepts. Never throws.
Future<bool> renewLmsSession(LmsClient client, Settings settings, AppStorage storage,
    {bool force = false, String where = 'app'}) async {
  // 0. The app, its background check and the keep-alive each keep the cookies
  //    in memory: another one may already have signed in again and saved it.
  try {
    String? session(List<Cookie> l) => l.where((c) => c.name.toLowerCase().contains('session')).map((c) => c.value).firstOrNull;
    final saved = await LmsClient(storage.cookieDir).currentCookies();
    final onDisk = session(saved);
    if (onDisk != null && onDisk != session(await client.currentCookies())) {
      await client.importCookies(saved);
      if (await client.isSignedIn()) {
        await SessionLog.add(storage, 'renewed:device', where);
        return true;
      }
    }
  } catch (_) {}
  try {
    if (await adoptServerSession(client) && await client.isSignedIn()) {
      await SessionLog.add(storage, 'renewed:server', where);
      return true;
    }
  } catch (_) {}
  try {
    if (!await BackgroundLogin.canTry(settings)) {
      await SessionLog.add(storage, 'failed:noPassword', where);
      return false;
    }
    if (await BackgroundLogin.run(client, settings, storage, force: force)) {
      await SessionLog.add(storage, 'renewed:signIn', where);
      await shareSessionIfNeeded(client, force: true);
      return true;
    }
    final st = await BackgroundLogin.status(storage);
    final waiting = st.nextTry != null && DateTime.now().isBefore(st.nextTry!) && !force;
    await SessionLog.add(storage, waiting ? 'failed:waiting' : 'failed:${st.result?.name ?? 'error'}', where);
  } catch (_) {}
  return false;
}

/// What happened to the LMS session, newest first (Profile › Sign-in), so
/// you can see why it ended and how it came back.
class SessionLog {
  SessionLog._();

  static const _max = 30;

  /// [event]: ended, signedIn, renewed:device|server|signIn,
  /// failed:noPassword|waiting|refused|timeout|error; [where]: app,
  /// background, alarm, login.
  static Future<void> add(AppStorage storage, String event, [String? where]) async {
    try {
      final state = await storage.readJson(storage.notifyStateFile);
      final list = [for (final e in (state['sessionLog'] as List? ?? const [])) if (e is Map) e];
      // The same event again within 10 minutes (several checks at once) once only.
      final first = list.isEmpty ? null : list.first;
      final at = DateTime.tryParse('${first?['at'] ?? ''}');
      if (first != null && first['e'] == event && at != null && DateTime.now().difference(at).inMinutes < 10) return;
      list.insert(0, {'at': DateTime.now().toIso8601String(), 'e': event, 'w': ?where});
      state['sessionLog'] = list.take(_max).toList();
      await storage.writeJson(storage.notifyStateFile, state);
    } catch (_) {}
  }

  /// The session answered a keep-alive.
  static Future<void> alive(AppStorage storage) async {
    try {
      final state = await storage.readJson(storage.notifyStateFile);
      state['sessionAliveAt'] = DateTime.now().toIso8601String();
      await storage.writeJson(storage.notifyStateFile, state);
    } catch (_) {}
  }

  static Future<List<SessionEvent>> read(AppStorage storage) async {
    final state = await storage.readJson(storage.notifyStateFile);
    return [
      for (final e in (state['sessionLog'] as List? ?? const []))
        if (e is Map && DateTime.tryParse('${e['at']}') != null)
          SessionEvent(DateTime.parse('${e['at']}'), '${e['e']}', e['w'] as String?),
    ];
  }

  static Future<DateTime?> aliveAt(AppStorage storage) async =>
      DateTime.tryParse('${(await storage.readJson(storage.notifyStateFile))['sessionAliveAt'] ?? ''}');
}

class SessionEvent {
  const SessionEvent(this.at, this.event, this.where);
  final DateTime at;
  final String event;
  final String? where;
}
