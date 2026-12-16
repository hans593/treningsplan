import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../coach.dart';
import '../exercises.dart';
import '../main.dart';
import '../models.dart';
import '../widgets.dart';
import '../workout_service.dart';
import '../workout_steps.dart';
import 'session_screen.dart' show logWeights;

class GuidedScreen extends StatefulWidget {
  final Session session;
  const GuidedScreen({super.key, required this.session});

  @override
  State<GuidedScreen> createState() => _GuidedScreenState();
}

class _GuidedScreenState extends State<GuidedScreen> {
  late List<WorkoutStep> _steps;
  int _i = 0;
  DateTime? _endsAt; // slutt for tidsstyrt steg
  Duration? _pausedLeft;
  Timer? _ticker;
  final _started = DateTime.now();
  bool _finished = false;
  Coach? _coach;
  int _lastCount = -1; // sist opplest nedtelling (3, 2, 1)
  List<Milestone> _milestones = const [];
  int _nextMs = 0; // neste beskjed underveis (25/50/75 %, 5 min igjen)
  int _total = 0;
  int _lastNotifMin = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ticker == null) {
      final app = AppScope.of(context);
      _steps = stepsFor(
        widget.session,
        senior: app.profile?.isSenior ?? false,
        profile: app.profile,
        swaps: app.exerciseSwaps,
        extraRest: app.extraRestSec,
      );
      _milestones = milestonesFor(widget.session, _steps);
      _total = totalSeconds(_steps);
      _coach = Coach(
          voice: app.voiceOn, music: app.musicMode, genre: app.musicGenre, keepScreenOn: !isWalk(widget.session));
      WorkoutService.start(widget.session.title, 'Økta pågår');
      _coach!.start().then((_) => _announce());
      _startStep();
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _coach?.dispose();
    WorkoutService.stop();
    super.dispose();
  }

  /// Les opp steget og bytt musikk etter om det er arbeid eller pause.
  void _announce([String extra = '']) {
    final step = _step;
    _coach?.phase(rest: step.isRest || step.isPrepare);
    _coach?.say([step.speech, extra].where((t) => t.isNotEmpty).join(' '));
  }

  int get _progress => progressSeconds(_steps, _i, _left.inMilliseconds <= 0 ? 0 : (_left.inMilliseconds / 1000).ceil());

  /// Beskjeder underveis som er passert. Hoppes det over flere, leses bare den siste.
  String _dueMilestone() {
    var text = '';
    final p = _progress;
    while (_nextMs < _milestones.length && _milestones[_nextMs].atSec <= p) {
      text = _milestones[_nextMs].speech;
      _nextMs++;
    }
    return text;
  }

  /// Tid igjen i varselet (oppdateres hvert minutt).
  void _updateNotification() {
    if (_total == 0) return;
    final left = _total - _progress;
    final min = (left / 60).ceil();
    if (min == _lastNotifMin) return;
    _lastNotifMin = min;
    WorkoutService.update(_pausedLeft != null ? 'Pause – $min min igjen' : '${_step.title} · $min min igjen av økta');
  }

  WorkoutStep get _step => _steps[_i];

  void _startStep({Duration carry = Duration.zero}) {
    final sec = _step.seconds;
    _endsAt = sec == null ? null : DateTime.now().add(Duration(seconds: sec)).subtract(carry);
    _pausedLeft = null;
    _lastCount = -1;
  }

  Duration get _left {
    if (_pausedLeft != null) return _pausedLeft!;
    if (_endsAt == null) return Duration.zero;
    return _endsAt!.difference(DateTime.now());
  }

  void _tick() {
    if (_finished || _pausedLeft != null || _endsAt == null) {
      setState(() {});
      return;
    }
    // Ta igjen steg som gikk ut mens skjermen var av.
    var left = _left;
    var advanced = false;
    while (left <= Duration.zero && _endsAt != null) {
      if (_i >= _steps.length - 1) {
        _finish();
        return;
      }
      _i++;
      advanced = true;
      _startStep(carry: -left);
      left = _left;
    }
    final secs = (left.inMilliseconds / 1000).ceil();
    if (advanced) {
      _signal();
      _announce(_dueMilestone());
    } else if (_step.countdown && secs <= 4) {
      // «Tre, to, en» de siste sekundene (beskjeder underveis venter til neste steg).
      if (secs <= 3 && secs >= 1 && secs != _lastCount) {
        _lastCount = secs;
        _coach?.say(const {3: 'tre', 2: 'to', 1: 'en'}[secs]!);
      }
    } else {
      final m = _dueMilestone();
      if (m.isNotEmpty) {
        HapticFeedback.mediumImpact();
        _coach?.say(m);
      }
    }
    _updateNotification();
    setState(() {});
  }

  void _signal() {
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
  }

  void _next() {
    if (_i >= _steps.length - 1) {
      _finish();
      return;
    }
    setState(() {
      _i++;
      _startStep();
    });
    _signal();
    _announce(_dueMilestone());
  }

  void _togglePause() {
    setState(() {
      if (_pausedLeft != null) {
        _endsAt = DateTime.now().add(_pausedLeft!);
        _pausedLeft = null;
        _coach?.resume();
        _coach?.say('Fortsetter.');
      } else if (_endsAt != null) {
        _pausedLeft = _left;
        _coach?.say('Klokka er stoppet.');
        _coach?.pause();
      }
      _lastNotifMin = -1;
    });
  }

  Future<void> _finish() async {
    if (_finished) return;
    _finished = true;
    _ticker?.cancel();
    WorkoutService.stop();
    _signal();
    final app = AppScope.of(context);
    _coach?.phase(rest: true);
    await _coach?.say(finishSpeech);
    final f = await askFeeling(context);
    app.markDone(widget.session, feeling: f ?? Feeling.passe);
    final t = widget.session.type;
    if (mounted && (t == SessionType.styrkeA || t == SessionType.styrkeB)) {
      await logWeights(context, widget.session);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _quit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Avslutte økta?'),
        content: const Text('Du kan fullføre den senere, eller markere den som gjennomført.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Fortsett økta')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Avslutt')),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  String _fmt(Duration d) {
    final s = d.inMilliseconds <= 0 ? 0 : (d.inMilliseconds / 1000).ceil();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final cs = Theme.of(context).colorScheme;
    final timed = step.seconds != null;
    final bg = step.isPrepare ? const Color(0xFF3D4842) : step.isRest ? const Color(0xFF2F6E55) : cs.primary;
    final elapsed = DateTime.now().difference(_started);
    final next = _i < _steps.length - 1 ? _steps[_i + 1] : null;
    final nextEx = nextExerciseAfterRest(_steps, _i);
    final app = AppScope.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _quit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.session.title),
          leading: IconButton(tooltip: 'Avslutt', icon: const Icon(Icons.close), onPressed: _quit),
          actions: [
            IconButton(
              tooltip: app.voiceOn ? 'Slå av stemme' : 'Slå på stemme',
              icon: Icon(app.voiceOn ? Icons.record_voice_over : Icons.voice_over_off),
              onPressed: () {
                app.setCoachSettings(voice: !app.voiceOn);
                _coach?.setVoice(app.voiceOn);
              },
            ),
            PopupMenuButton<Object>(
              tooltip: 'Musikk',
              icon: Icon(app.musicMode == MusicMode.av ? Icons.music_off : Icons.music_note),
              onSelected: (v) {
                if (v is MusicMode) {
                  app.setCoachSettings(music: v);
                  _coach?.setMusic(v).then((_) => _coach?.phase(rest: _step.isRest || _step.isPrepare));
                } else if (v is MusicGenre) {
                  app.setCoachSettings(genre: v, music: MusicMode.appen);
                  _coach?.setGenre(v);
                  _coach?.setMusic(MusicMode.appen).then((_) => _coach?.phase(rest: _step.isRest || _step.isPrepare));
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem<Object>(enabled: false, height: 32, child: Text('MUSIKKTYPE')),
                for (final g in MusicGenre.values)
                  CheckedPopupMenuItem<Object>(
                    value: g,
                    checked: app.musicMode == MusicMode.appen && app.musicGenre == g,
                    child: Text(g.label),
                  ),
                const PopupMenuDivider(),
                CheckedPopupMenuItem<Object>(
                  value: MusicMode.egen,
                  checked: app.musicMode == MusicMode.egen,
                  child: const Text('Egen musikk, radio eller podkast'),
                ),
                CheckedPopupMenuItem<Object>(
                  value: MusicMode.av,
                  checked: app.musicMode == MusicMode.av,
                  child: const Text('Ingen musikk'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text('Steg ${_i + 1} av ${_steps.length}',
                          style: const TextStyle(color: Color(0xFFCFE3D7), fontWeight: FontWeight.w600)),
                    ),
                    if (step.isWork)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: brandOrange, borderRadius: BorderRadius.circular(99)),
                        child: const Text('JOBB', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                    if (step.isRest)
                      const Text('PAUSE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                  ]),
                  const SizedBox(height: 10),
                  Text(step.title,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (timed)
                    Text(_fmt(_left),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 84, fontWeight: FontWeight.w700, height: 1,
                            fontFeatures: [FontFeature.tabularFigures()]))
                  else
                    Text(step.subtitle,
                        style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700)),
                  if (timed) ...[
                    const SizedBox(height: 8),
                    Text(step.subtitle, style: const TextStyle(color: Color(0xFFE6F0EA), fontSize: 15)),
                  ],
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (_i + 1) / _steps.length,
                      minHeight: 6,
                      color: Colors.white,
                      backgroundColor: const Color(0xFF3F7A60),
                    ),
                  ),
                ]),
              ),
              if (step.exerciseId != null) ...[
                const SizedBox(height: 16),
                Center(
                  child: GestureDetector(
                    onTap: () => _showCue(step.exerciseId!),
                    child: ExerciseFigure(step.exerciseId!, size: 180),
                  ),
                ),
                const SizedBox(height: 8),
                Text(exercises[step.exerciseId!]!.cue,
                    textAlign: TextAlign.center, style: const TextStyle(color: muted, fontSize: 14)),
              ],
              if (nextEx != null) ...[
                const SizedBox(height: 16),
                _NextExercisePanel(step: nextEx, onTap: () => _showCue(nextEx.exerciseId!)),
              ],
              const SizedBox(height: 16),
              if (next != null && nextEx == null)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.arrow_forward),
                    title: Text('Neste: ${next.title}'),
                    subtitle: next.seconds != null ? Text(fmtSek(next.seconds!)) : Text(next.subtitle),
                  ),
                ),
              if (_milestones.isNotEmpty && _steps.length > 2) ...[
                const SizedBox(height: 8),
                Text('Igjen av økta: ${_fmt(Duration(seconds: _total - _progress))}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ],
              if (_milestones.isNotEmpty) ...[
                const SizedBox(height: 6),
                const Text('Du får beskjed etter en firedel, halvveis, tre firedeler og 5 min før slutt. '
                    'Du kan låse skjermen og høre på radio eller podkast.',
                    textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 14)),
              ],
              const SizedBox(height: 8),
              Text('Total tid: ${_fmt(elapsed)}', textAlign: TextAlign.center, style: const TextStyle(color: muted)),
              const SizedBox(height: 16),
              if (timed)
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _togglePause,
                      child: Text(_pausedLeft != null ? 'Fortsett' : 'Pause'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton(onPressed: _next, child: const Text('Hopp over'))),
                ])
              else
                FilledButton(onPressed: _next, child: const Text('Ferdig – neste')),
              const SizedBox(height: 10),
              TextButton(onPressed: _finish, child: const Text('Fullfør økta nå')),
              if (widget.session.type == SessionType.motbakke || widget.session.type == SessionType.kondisjon)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Stopp ved brystsmerter, svimmelhet eller uvanlig tung pust.',
                      textAlign: TextAlign.center, style: TextStyle(color: warnFg, fontSize: 14)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCue(String id) {
    final ex = exercises[id]!;
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ex.name),
        content: Text('${ex.cue}\n\nLettere: ${ex.easier}'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }
}

/// Vises i pausene i styrkeøkter: hvilken øvelse som kommer etter pausen, og hvordan den gjøres.
class _NextExercisePanel extends StatelessWidget {
  final WorkoutStep step;
  final VoidCallback onTap;
  const _NextExercisePanel({required this.step, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ex = exercises[step.exerciseId!]!;
    final cs = Theme.of(context).colorScheme;
    final round = RegExp(r'runde \d+ av \d+').firstMatch(step.title)?.group(0);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDCE6DF)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('NESTE ØVELSE ETTER PAUSEN',
            style: TextStyle(color: brandOrange, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 0.5)),
        const SizedBox(height: 6),
        Text(ex.name, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.15)),
        const SizedBox(height: 4),
        Text([if (round != null) round[0].toUpperCase() + round.substring(1), step.subtitle].join(' · '),
            style: TextStyle(color: cs.primary, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        Center(
          child: GestureDetector(
            onTap: onTap,
            child: ExerciseFigure(ex.id, size: 200),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Slik gjør du den', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final (n, t) in cuePoints(ex.cue).indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
                child: Text('${n + 1}', style: TextStyle(color: cs.onPrimaryContainer, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(t, style: const TextStyle(fontSize: 16, height: 1.35))),
            ]),
          ),
        const SizedBox(height: 4),
        _line(Icons.fitness_center, 'Trener', ex.muscles),
        const SizedBox(height: 6),
        _line(Icons.south_east, 'Lettere variant', ex.easier),
      ]),
    );
  }

  Widget _line(IconData icon, String label, String text) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: text),
          ]), style: const TextStyle(fontSize: 15, color: muted)),
        ),
      ]);
}
