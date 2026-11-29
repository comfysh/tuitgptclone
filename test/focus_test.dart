import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuitmate/core/storage.dart';
import 'package:tuitmate/services/focus.dart';

void main() {
  late Directory tmp;
  late AppStorage storage;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tuitmate_focus');
    storage = AppStorage.useDirectory(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a focus session survives closing the app and counts when finished', () async {
    final t0 = DateTime(2026, 11, 30, 10); // Monday
    await FocusLog.start(storage, 25, 'Database', now: t0);
    var (running, sessions) = await FocusLog.load(storage); // "after reopening"
    expect((running!.subject, running.left(t0.add(const Duration(minutes: 10)))), ('Database', const Duration(minutes: 15)));
    expect(running.left(t0.add(const Duration(hours: 1))), Duration.zero);
    // Finished long after its end: the planned 25 minutes count.
    expect(await FocusLog.finish(storage, now: t0.add(const Duration(hours: 2))), 25);
    (running, sessions) = await FocusLog.load(storage);
    expect(running, isNull);
    expect(sessions.single.minutes, 25);
  });

  test('stopped early: counted from 5 minutes on', () async {
    final t0 = DateTime(2026, 12, 1, 9);
    await FocusLog.start(storage, 45, 'Fizika', now: t0);
    expect(await FocusLog.finish(storage, now: t0.add(const Duration(minutes: 3))), 0);
    await FocusLog.start(storage, 45, 'Fizika', now: t0);
    expect(await FocusLog.finish(storage, now: t0.add(const Duration(minutes: 20))), 20);
    expect(await FocusLog.finish(storage), 0); // nothing running
  });

  test('the week: since Monday, per subject, biggest first', () {
    final s = [
      FocusSession(DateTime(2026, 11, 29, 20), 60, 'Old week'), // Sunday before
      FocusSession(DateTime(2026, 11, 30, 9), 25, 'Fizika'),
      FocusSession(DateTime(2026, 12, 1, 9), 45, 'Database'),
      FocusSession(DateTime(2026, 12, 2, 9), 25, 'Fizika'),
    ];
    expect(FocusLog.week(s, DateTime(2026, 12, 3, 12)), [('Fizika', 50), ('Database', 45)]);
  });
}
