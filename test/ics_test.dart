import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tuitmate/core/ics.dart';
import 'package:tuitmate/core/settings.dart';
import 'package:tuitmate/lms/models.dart';
import 'package:tuitmate/lms/snapshot.dart';

void main() {
  test('deadlines, exams and classes become calendar events', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final now = DateTime(2026, 11, 30, 9); // a Monday
    const course = Course(id: 1, subject: 'Ma\'lumotlar bazasi', subjectId: 12);
    Assignment task(String name, DateTime due, {bool done = false}) => Assignment(
          courseId: 1,
          courseName: course.subject,
          name: name,
          deadline: due,
          uploadId: name.length,
          activityId: name.length,
          uploadedFile: done ? const LmsFile('a.docx', 'https://x/a.docx') : null,
        );
    final snap = LmsSnapshot(
      courses: const [course],
      coursePages: {
        1: CoursePage(const CourseRating(), [
          task('Lab 3; SQL, JOIN — a very long title that has to be folded across several lines of the file', DateTime(2026, 12, 2, 23, 59)),
          task('Handed in', DateTime(2026, 12, 3, 23, 59), done: true), // not open: no event
          task('Old', DateTime(2026, 11, 20, 23, 59)), // past: no event
        ]),
      },
      finals: [ExamFinal(subject: course.subject, subjectId: 12, date: DateTime(2026, 12, 20), from: '09:00', room: 'A-305', timeLimit: 80)],
      schedule: [ScheduleItem(start: DateTime(2026, 11, 30, 13, 30), title: 't', subject: 'Fizika', room: 'B-21', type: LessonType.lecture)],
      updatedAt: now,
    );
    final ics = buildIcs(snap, settings, now: now, classDays: 7);
    expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(ics, endsWith('END:VCALENDAR\r\n'));
    expect('BEGIN:VEVENT'.allMatches(ics).length, 3); // 1 task, 1 exam, 1 class this week
    expect(ics, contains(r'Lab 3\; SQL\, JOIN'));
    for (final line in ics.split('\r\n')) {
      expect(line.length, lessThanOrEqualTo(75), reason: line);
    }
    final exam = DateTime(2026, 12, 20, 9).toUtc();
    expect(ics, contains('DTSTART:${exam.year}${exam.month}${exam.day}T${exam.hour.toString().padLeft(2, '0')}0000Z'));
    expect(ics, contains('TRIGGER:-PT1440M'));
    // The same data gives the same event ids (importing again updates).
    final uids = RegExp(r'UID:(\S+)').allMatches(ics).map((m) => m[1]).toList();
    expect(RegExp(r'UID:(\S+)').allMatches(buildIcs(snap, settings, now: now, classDays: 7)).map((m) => m[1]).toList(), uids);
  });
}
