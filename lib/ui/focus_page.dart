import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../core/strings.dart';
import '../services/focus.dart';
import '../services/notifier.dart';
import 'widgets.dart';

/// Focus timer: one subject, 25–90 minutes, a ring that fills up, a
/// notification at the end (also with the app closed), and the week's study
/// time per subject.
class FocusPage extends StatefulWidget {
  const FocusPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FocusPage()));

  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> {
  static const _lengths = [25, 45, 60, 90];

  RunningFocus? _running;
  List<FocusSession> _sessions = const [];
  String? _subject;
  int _minutes = 25;
  Timer? _tick;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final (running, sessions) = await FocusLog.load(context.read<AppState>().storage);
    if (!mounted) return;
    setState(() {
      _running = running;
      _sessions = sessions;
      _loaded = true;
    });
    // Its time ran out while the app was closed.
    if (running != null && running.left(DateTime.now()) == Duration.zero) await _finish(done: true);
  }

  void _onTick() {
    final r = _running;
    if (!mounted || r == null) return;
    if (r.left(DateTime.now()) == Duration.zero) {
      unawaited(_finish(done: true));
    } else {
      setState(() {});
    }
  }

  Future<void> _start(List<String> subjects) async {
    final app = context.read<AppState>();
    final s = S.read(context);
    final subject = _subject ?? (subjects.isEmpty ? s['fcOther'] : subjects.first);
    final r = await FocusLog.start(app.storage, _minutes, subject);
    await Notifier.scheduleFocusEnd(r.end, s['fcDoneTitle'], s.f('fcDoneBody', {'n': r.minutes, 'subject': subject}));
    if (mounted) setState(() => _running = r);
  }

  Future<void> _finish({bool done = false}) async {
    final app = context.read<AppState>();
    final s = S.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final subject = _running?.subject ?? '';
    _running = null;
    if (!done) await Notifier.cancelFocusEnd();
    final counted = await FocusLog.finish(app.storage);
    final (_, sessions) = await FocusLog.load(app.storage);
    if (!mounted) return;
    setState(() => _sessions = sessions);
    messenger.showSnackBar(SnackBar(
      content: Text(counted > 0 ? s.f('fcSaved', {'n': counted, 'subject': subject}) : s['fcTooShort']),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final subjects = [for (final c in app.snapshot.courses) c.subject, s['fcOther']];
    final now = DateTime.now();
    final r = _running;
    final total = Duration(minutes: r?.minutes ?? _minutes);
    final left = r?.left(now) ?? total;
    final progress = r == null ? 0.0 : (1 - left.inSeconds / total.inSeconds).clamp(0.0, 1.0);
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(left.inMinutes)}:${two(left.inSeconds % 60)}';
    final week = FocusLog.week(_sessions, now);
    final weekTotal = week.fold<int>(0, (a, e) => a + e.$2);
    final top = week.isEmpty ? 1 : week.first.$2;

    return Scaffold(
      appBar: AppBar(title: Text(s['fcTitle'])),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
              Center(
                child: SizedBox(
                  width: 230,
                  height: 230,
                  child: Stack(alignment: Alignment.center, children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: r == null ? 0 : progress,
                        strokeWidth: 12,
                        backgroundColor: cs.surfaceContainerHighest,
                        color: cs.primary,
                      ),
                    ),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(clock,
                          style: TextStyle(fontFamily: serif, fontSize: 48, fontWeight: FontWeight.w700, fontFeatures: tabular, color: cs.onSurface)),
                      Text(r == null ? s.f('fcMin', {'n': _minutes}) : '${r.subject} · ${s['fcLeft']}',
                          maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant)),
                    ]),
                  ]),
                ),
              ),
              const SizedBox(height: 20),
              if (r == null) ...[
                Text(s['fcSubject'], style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final sub in subjects)
                    ChoiceChip(
                      label: Text(sub, overflow: TextOverflow.ellipsis),
                      selected: (_subject ?? subjects.first) == sub,
                      onSelected: (_) => setState(() => _subject = sub),
                    ),
                ]),
                const SizedBox(height: 16),
                Text(s['fcLength'], style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (final m in _lengths)
                    ChoiceChip(label: Text(s.f('fcMin', {'n': m})), selected: _minutes == m, onSelected: (_) => setState(() => _minutes = m)),
                ]),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => _start(subjects),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(s['fcStart']),
                ),
                const SizedBox(height: 8),
                Text(s['fcHint'], style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
              ] else
                OutlinedButton.icon(
                  onPressed: () => _finish(),
                  icon: const Icon(Icons.stop_rounded),
                  label: Text(s['fcStop']),
                ),
              SectionHeader(s['fcWeek'], action: weekTotal == 0 ? null : fmtDuration(Duration(minutes: weekTotal), s.lang)),
              AppCard(
                child: week.isEmpty
                    ? Text(s['fcNone'], style: TextStyle(color: cs.onSurfaceVariant))
                    : Column(children: [
                        for (final (subject, minutes) in week)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(child: Text(subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                                Text(fmtDuration(Duration(minutes: minutes), s.lang),
                                    style: TextStyle(color: cs.onSurfaceVariant, fontFeatures: tabular)),
                              ]),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(value: minutes / top, minHeight: 6, backgroundColor: cs.surfaceContainerHighest),
                              ),
                            ]),
                          ),
                      ]),
              ),
            ]),
    );
  }
}

/// Today › Study time: this week's focus total, or the session running now.
class FocusCard extends StatefulWidget {
  const FocusCard({super.key});

  @override
  State<FocusCard> createState() => _FocusCardState();
}

class _FocusCardState extends State<FocusCard> {
  RunningFocus? _running;
  int _week = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (running, sessions) = await FocusLog.load(context.read<AppState>().storage);
    if (!mounted) return;
    setState(() {
      _running = running;
      _week = FocusLog.week(sessions, DateTime.now()).fold<int>(0, (a, e) => a + e.$2);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final r = _running;
    final left = r?.left(DateTime.now());
    final text = r != null && left! > Duration.zero
        ? s.f('fcRunning', {'t': fmtDuration(left, s.lang)})
        : _week > 0
            ? s.f('fcWeekTotal', {'t': fmtDuration(Duration(minutes: _week), s.lang)})
            : s['fcStartFocus'];
    return AppCard(
      onTap: () async {
        await FocusPage.open(context);
        await _load();
      },
      child: Row(children: [
        TintIcon(Icons.timer_outlined, color: cs.primary, size: 38),
        const SizedBox(width: 14),
        Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
        Icon(Icons.play_circle_outline_rounded, color: cs.primary),
      ]),
    );
  }
}
