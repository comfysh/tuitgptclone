import '../core/storage.dart';

/// One finished focus session.
class FocusSession {
  const FocusSession(this.start, this.minutes, this.subject);
  final DateTime start;
  final int minutes;
  final String subject;

  Map<String, dynamic> toJson() => {'start': start.toIso8601String(), 'minutes': minutes, 'subject': subject};

  static FocusSession? fromJson(Object? j) {
    if (j is! Map) return null;
    final start = DateTime.tryParse('${j['start']}');
    final minutes = (j['minutes'] as num?)?.toInt();
    if (start == null || minutes == null || minutes <= 0) return null;
    return FocusSession(start, minutes, '${j['subject'] ?? ''}');
  }
}

/// The session running now: it survives closing the app (the end time is saved).
class RunningFocus {
  const RunningFocus(this.start, this.minutes, this.subject);
  final DateTime start;
  final int minutes;
  final String subject;

  DateTime get end => start.add(Duration(minutes: minutes));
  Duration left(DateTime now) => end.isAfter(now) ? end.difference(now) : Duration.zero;
}

/// Focus timer storage (focus.json): finished sessions (the last 500) and
/// the running one. A session counts when at least [minCount] minutes were done.
class FocusLog {
  FocusLog._();

  static const minCount = 5;

  static Future<(RunningFocus?, List<FocusSession>)> load(AppStorage storage) async {
    final j = await storage.readJson(storage.focusFile);
    final r = j['running'];
    RunningFocus? running;
    if (r is Map) {
      final start = DateTime.tryParse('${r['start']}');
      final minutes = (r['minutes'] as num?)?.toInt();
      if (start != null && minutes != null) running = RunningFocus(start, minutes, '${r['subject'] ?? ''}');
    }
    final sessions = [for (final e in (j['sessions'] as List? ?? const [])) ?FocusSession.fromJson(e)];
    return (running, sessions);
  }

  static Future<void> _save(AppStorage storage, RunningFocus? running, List<FocusSession> sessions) =>
      storage.writeJson(storage.focusFile, {
        'v': 1,
        if (running != null)
          'running': {'start': running.start.toIso8601String(), 'minutes': running.minutes, 'subject': running.subject},
        'sessions': [for (final s in sessions.length > 500 ? sessions.sublist(sessions.length - 500) : sessions) s.toJson()],
      });

  static Future<RunningFocus> start(AppStorage storage, int minutes, String subject, {DateTime? now}) async {
    final (_, sessions) = await load(storage);
    final r = RunningFocus(now ?? DateTime.now(), minutes, subject);
    await _save(storage, r, sessions);
    return r;
  }

  /// Ends the running session (early, or because its time is up) and keeps
  /// it when long enough. Returns the minutes counted (0 when none).
  static Future<int> finish(AppStorage storage, {DateTime? now}) async {
    final (running, sessions) = await load(storage);
    if (running == null) return 0;
    final t = now ?? DateTime.now();
    final done = (t.isAfter(running.end) ? running.minutes : t.difference(running.start).inMinutes).clamp(0, running.minutes);
    if (done >= minCount) sessions.add(FocusSession(running.start, done, running.subject));
    await _save(storage, null, sessions);
    return done >= minCount ? done : 0;
  }

  /// Minutes per subject since Monday of [now]'s week, biggest first.
  static List<(String, int)> week(List<FocusSession> sessions, DateTime now) {
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    final by = <String, int>{};
    for (final s in sessions) {
      if (s.start.isBefore(monday)) continue;
      by[s.subject] = (by[s.subject] ?? 0) + s.minutes;
    }
    return by.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
  }
}
