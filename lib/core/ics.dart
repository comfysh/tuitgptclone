import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

import '../lms/snapshot.dart';
import 'insights.dart';
import 'settings.dart';
import 'timetable.dart';

/// Your deadlines, exams and the coming weeks' classes as an iCalendar
/// (.ics) file, for Google Calendar, Outlook or the phone's calendar app.
/// Importing it again updates the same events (stable UIDs) instead of
/// adding copies.
String buildIcs(LmsSnapshot snap, Settings settings, {DateTime? now, int classDays = 14, String deadlineLabel = 'Deadline'}) {
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final b = StringBuffer()
    ..write('BEGIN:VCALENDAR\r\n')
    ..write('VERSION:2.0\r\n')
    ..write('PRODID:-//TuitMate//LMS calendar//EN\r\n')
    ..write('CALSCALE:GREGORIAN\r\n')
    ..write('METHOD:PUBLISH\r\n')
    ..write(_line('X-WR-CALNAME', 'TuitMate'));

  void event({
    required String uid,
    required DateTime start,
    required DateTime end,
    required String summary,
    String? location,
    String? description,
    List<Duration> alarms = const [],
  }) {
    b
      ..write('BEGIN:VEVENT\r\n')
      ..write(_line('UID', '${_hash(uid)}@tuitmate'))
      ..write('DTSTAMP:${_utc(t)}\r\n')
      ..write('DTSTART:${_utc(start)}\r\n')
      ..write('DTEND:${_utc(end)}\r\n')
      ..write(_line('SUMMARY', summary));
    if (location != null && location.isNotEmpty) b.write(_line('LOCATION', location));
    if (description != null && description.isNotEmpty) b.write(_line('DESCRIPTION', description));
    for (final a in alarms) {
      b
        ..write('BEGIN:VALARM\r\n')
        ..write('ACTION:DISPLAY\r\n')
        ..write(_line('DESCRIPTION', summary))
        ..write('TRIGGER:-PT${a.inMinutes}M\r\n')
        ..write('END:VALARM\r\n');
    }
    b.write('END:VEVENT\r\n');
  }

  // Open tasks: a half-hour block ending at the deadline, reminders a day and 3 hours before.
  for (final a in snap.assignments) {
    final d = a.deadline;
    if (d == null || !isOpenTask(a) || d.isBefore(t)) continue;
    event(
      uid: 'task|${a.key}',
      start: d.subtract(const Duration(minutes: 30)),
      end: d,
      summary: '$deadlineLabel: ${a.title}',
      description: [a.courseName, ?a.taskType, ?a.teacher].join(' · '),
      alarms: const [Duration(days: 1), Duration(hours: 3)],
    );
  }

  // Exams.
  for (final f in snap.finals) {
    final s = f.startsAt;
    if (s == null || s.isBefore(today)) continue;
    event(
      uid: 'exam|${f.key}',
      start: s,
      end: s.add(Duration(minutes: f.timeLimit ?? 80)),
      summary: f.subject,
      location: f.room,
      description: f.stream,
      alarms: const [Duration(days: 1), Duration(hours: 2)],
    );
  }

  // Classes of the coming days (odd/even weeks already applied).
  for (var i = 0; i < classDays; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    for (final c in classesOn(day, settings, snap)) {
      event(
        uid: 'class|${c.start.toIso8601String()}|${c.item.displaySubject}',
        start: c.start,
        end: c.end,
        summary: c.item.displaySubject,
        location: c.item.room,
        description: [?c.topic, ?c.item.stream].join(' · '),
      );
    }
  }

  b.write('END:VCALENDAR\r\n');
  return b.toString();
}

String _hash(String s) => crypto.sha1.convert(utf8.encode(s)).toString();

String _utc(DateTime d) {
  final u = d.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}

/// "NAME:value" with the value escaped and the line folded at 75 bytes (RFC 5545).
String _line(String name, String value) {
  final escaped = value.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll(RegExp(r'\r?\n'), r'\n');
  final bytes = utf8.encode('$name:$escaped');
  final out = StringBuffer();
  var start = 0, limit = 75;
  while (start < bytes.length) {
    var end = start + limit < bytes.length ? start + limit : bytes.length;
    // Don't cut a UTF-8 character in half.
    while (end < bytes.length && end > start && (bytes[end] & 0xC0) == 0x80) {
      end--;
    }
    if (start > 0) out.write(' ');
    out.write(utf8.decode(bytes.sublist(start, end)));
    out.write('\r\n');
    start = end;
    limit = 74; // continuation lines start with a space
  }
  return out.toString();
}
