import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../core/ics.dart';
import '../core/strings.dart';

/// Saves your deadlines, exams and the next two weeks of classes as
/// TuitMate.ics (Downloads) and opens it, so the phone or PC offers to add
/// the events to its calendar (Google Calendar, Outlook…).
Future<void> exportCalendar(BuildContext context) async {
  final app = context.read<AppState>();
  final s = S.read(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final ics = buildIcs(app.snapshot, app.settings, deadlineLabel: s['calDeadline']);
    final dir = await app.storage.downloadsDir();
    final file = File('${dir.path}${Platform.pathSeparator}TuitMate.ics');
    await file.writeAsString(ics, flush: true);
    messenger.showSnackBar(SnackBar(
      content: Text(s.f('calSaved', {'path': file.path})),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: s['open'], onPressed: () => OpenFilex.open(file.path, type: 'text/calendar')),
    ));
    await OpenFilex.open(file.path, type: 'text/calendar');
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('${s['error']}: $e')));
  }
}
