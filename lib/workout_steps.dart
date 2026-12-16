// Gjør en økt om til steg for den guidede timeren, med tekst som leses opp.

import 'exercises.dart';
import 'models.dart';

class WorkoutStep {
  final String title;
  final String subtitle;
  final int? seconds; // null = manuelt steg ("Ferdig")
  final String? exerciseId;
  final bool isRest;
  final bool isWork; // arbeid (sett, intervall)
  final bool isPrepare; // «gjør deg klar» før økta starter
  final String speech; // leses opp når steget starter
  final bool countdown; // «tre, to, en» før steget slutter

  const WorkoutStep(
    this.title,
    this.subtitle, {
    this.seconds,
    this.exerciseId,
    this.isRest = false,
    this.isWork = false,
    this.isPrepare = false,
    this.speech = '',
    this.countdown = false,
  });
}

/// Sekunder per sett i Styrke A (kontrollert tempo, ca. 3–4 sek per repetisjon).
int strengthSetSeconds(String id, Session s) {
  final heavy = s.rounds >= 3;
  if (id == 'planke') return heavy ? 45 : 30;
  return heavy ? 50 : 40;
}

/// Gjør tekst lettere å lese opp: «10–12» → «10 til 12», «/» → «per».
String spoken(String t) =>
    t.replaceAllMapped(RegExp(r'(\d+)\s*[–-]\s*(\d+)'), (m) => '${m[1]} til ${m[2]}').replaceAll(' / ', ' per ');

String _tid(int sec) {
  if (sec % 60 == 0) {
    final m = sec ~/ 60;
    return m == 1 ? 'ett minutt' : '$m minutter';
  }
  if (sec > 60) return '${sec ~/ 60} minutter og ${sec % 60} sekunder';
  return '$sec sekunder';
}

String sessionName(Session s) => switch (s.type) {
      SessionType.styrkeA => 'Styrke A, hele kroppen',
      SessionType.styrkeB => 'Styrke B, sirkel ${s.circuit}',
      SessionType.motbakke => 'Motbakkeintervaller, ${s.reps} drag',
      _ => s.title,
    };

/// [extraRest] legges til alle pauser (innstillingen «lengre pauser»).
List<WorkoutStep> stepsFor(
  Session s, {
  bool senior = false,
  Profile? profile,
  Map<String, String> swaps = const {},
  int extraRest = 0,
}) {
  final steps = <WorkoutStep>[
    WorkoutStep('Gjør deg klar', sessionName(s),
        seconds: 10,
        isPrepare: true,
        speech: '${spoken(sessionName(s))}. Gjør deg klar. Økta starter om ti sekunder.',
        countdown: true),
  ];

  // Legg til en pause med opplesning av neste øvelse.
  void rest(String title, String sub, int base, String nextName) {
    final sec = base + extraRest;
    steps.add(WorkoutStep(title, sub,
        seconds: sec, isRest: true, countdown: sec >= 15, speech: 'Pause. Hvil i ${_tid(sec)}. Neste: $nextName.'));
  }

  switch (s.type) {
    case SessionType.motbakke:
      final ski = s.ski;
      steps.add(WorkoutStep('Oppvarming', ski ? 'Rolig skigåing, øk tempoet gradvis' : 'Rask gange, øk tempoet gradvis',
          seconds: 600,
          speech: ski
              ? 'Start økt. Oppvarming på ski i ti minutter. Øk tempoet gradvis.'
              : 'Start økt. Oppvarming med rask gange i ti minutter. Øk tempoet gradvis.',
          countdown: true));
      for (var i = 1; i <= s.reps; i++) {
        steps.add(WorkoutStep('Opp bakken – drag $i av ${s.reps}',
            ski ? 'Diagonalgang eller fiskebein. Anstrengelse 7–8 av 10.' : 'Rask gange eller lett løping. Anstrengelse 7–8 av 10.',
            seconds: s.workSec,
            isWork: true,
            countdown: true,
            speech: 'Start. Drag $i av ${s.reps}. Opp bakken i ${_tid(s.workSec)}.'));
        if (i < s.reps) {
          final r = s.restSec + extraRest;
          steps.add(WorkoutStep(ski ? 'Rolig ned' : 'Rolig ned',
              ski ? 'Gli rolig ned og hent deg inn' : 'Gå rolig ned bakken og hent deg inn',
              seconds: r,
              isRest: true,
              countdown: true,
              speech: ski ? 'Pause. Gli rolig ned og hent deg inn i ${_tid(r)}.' : 'Pause. Gå rolig ned i ${_tid(r)}.'));
        }
      }
      steps.add(WorkoutStep(ski ? 'Jevn skigåing' : 'Rask gange', 'Jevnt tempo, du kan fortsatt snakke',
          seconds: 900,
          countdown: true,
          speech: ski ? 'Bra! Nå jevn skigåing i femten minutter.' : 'Bra! Nå rask gange i femten minutter.'));
      steps.add(WorkoutStep('Nedtrapping', ski ? 'Rolig på ski' : 'Rolig gange',
          seconds: 300,
          speech: ski ? 'Nedtrapping. Rolig på ski i fem minutter.' : 'Nedtrapping. Rolig gange i fem minutter.',
          countdown: true));
    case SessionType.styrkeA:
    case SessionType.styrkeB:
      final a = s.type == SessionType.styrkeA;
      steps.add(const WorkoutStep('Oppvarming', 'Marsj på stedet, armsirkler, rolige knebøy',
          seconds: 360,
          countdown: true,
          speech: 'Start økt. Oppvarming i seks minutter. Marsj på stedet, armsirkler og rolige knebøy.'));
      final ids = exercisesFor(s, profile: profile, swaps: swaps);
      for (var r = 1; r <= s.rounds; r++) {
        for (var k = 0; k < ids.length; k++) {
          final id = ids[k];
          final ex = exercises[id]!;
          final sec = a ? strengthSetSeconds(id, s) : s.workSec;
          final target = a ? repsFor(id, s) : 'Kontrollert tempo, god teknikk';
          final roundTxt = k == 0 ? 'Runde $r av ${s.rounds}. ' : '';
          steps.add(WorkoutStep('${ex.name} – runde $r av ${s.rounds}', target,
              seconds: sec,
              exerciseId: id,
              isWork: true,
              countdown: true,
              speech: '${roundTxt}Start. ${ex.name}. '
                  '${a && id != 'planke' ? '${spoken(target)}.' : '${_tid(sec)}.'}'));
          final lastEx = k == ids.length - 1;
          if (lastEx && r == s.rounds) continue;
          final next = exercises[ids[(k + 1) % ids.length]]!.name;
          if (lastEx) {
            rest('Pause mellom runder', 'Drikk litt og pust rolig', a ? 120 : 90, '$next, runde ${r + 1}');
          } else {
            rest('Pause', a ? 'Rist løs og pust rolig' : 'Gjør klar neste øvelse', a ? 60 : s.restSec, next);
          }
        }
      }
      if (senior) {
        steps.add(const WorkoutStep('Balanse – venstre bein', 'Stå ved en stødig benk',
            seconds: 30, exerciseId: 'balanse', speech: 'Balanse. Stå på venstre bein i tretti sekunder.', countdown: true));
        steps.add(const WorkoutStep('Balanse – høyre bein', 'Stå ved en stødig benk',
            seconds: 30, exerciseId: 'balanse', speech: 'Bytt. Høyre bein i tretti sekunder.', countdown: true));
      }
    case SessionType.langtur:
      steps.add(WorkoutStep(s.ski ? 'Langtur på ski' : 'Langtur',
          s.ski ? 'Rolig og jevnt på ski. Du skal kunne snakke.' : 'Rask gange i variert terreng. Du skal kunne snakke.',
          seconds: s.minutes * 60,
          countdown: true,
          speech: s.ski
              ? 'Start økt. Langtur på ski i ${_tid(s.minutes * 60)}. God tur!'
              : 'Start økt. Langtur i ${_tid(s.minutes * 60)}. God tur!'));
    case SessionType.kondisjon:
      steps.add(WorkoutStep(s.title,
          s.ski ? 'Kupert løype, jobb litt i motbakkene. Anstrengelse 4–6.' : 'Veksle mellom jogging og rask gange. Anstrengelse 4–6.',
          seconds: s.minutes * 60, countdown: true, speech: 'Start økt. ${s.title} i ${_tid(s.minutes * 60)}.'));
    case SessionType.restitusjon:
      steps.add(WorkoutStep(s.title, 'Rolig tempo, løs opp kroppen',
          seconds: s.minutes * 60, countdown: true, speech: 'Start økt. ${s.title} i ${_tid(s.minutes * 60)}.'));
  }
  return steps;
}

/// Øvelsen som kommer etter pausen i steg [i] – null hvis steg [i] ikke er en pause
/// eller neste steg ikke er en øvelse (f.eks. motbakkedrag eller slutt).
WorkoutStep? nextExerciseAfterRest(List<WorkoutStep> steps, int i) {
  if (i < 0 || i >= steps.length - 1 || !steps[i].isRest) return null;
  final n = steps[i + 1];
  return n.exerciseId != null && exercises.containsKey(n.exerciseId) ? n : null;
}

/// Deler en instruks i korte punkter (én setning per punkt).
List<String> cuePoints(String cue) => cue
    .split(RegExp(r'(?<=[.!])\s+'))
    .map((t) => t.trim().replaceAll(RegExp(r'\.$'), ''))
    .where((t) => t.isNotEmpty)
    .toList();

/// Turøkter (alt som ikke er styrke) får beskjed underveis om hvor langt man er kommet.
bool isWalk(Session s) => s.type != SessionType.styrkeA && s.type != SessionType.styrkeB;

/// En beskjed underveis: [atSec] sekunder ut i økta (gjør-deg-klar ikke medregnet).
class Milestone {
  final int atSec;
  final String speech;
  const Milestone(this.atSec, this.speech);
}

/// Planlagt lengde på økta i sekunder, uten «gjør deg klar».
int totalSeconds(List<WorkoutStep> steps) =>
    steps.where((st) => !st.isPrepare).fold(0, (a, st) => a + (st.seconds ?? 0));

/// Hvor langt ut i økta man er (sekunder) når steg [i] har [leftSec] igjen.
int progressSeconds(List<WorkoutStep> steps, int i, int leftSec) {
  var sum = 0;
  for (var k = 0; k < i; k++) {
    if (!steps[k].isPrepare) sum += steps[k].seconds ?? 0;
  }
  final cur = steps[i];
  if (!cur.isPrepare && cur.seconds != null) sum += (cur.seconds! - leftSec).clamp(0, cur.seconds!);
  return sum;
}

String _minIgjen(int sec) {
  final m = (sec / 60).round();
  return m <= 1 ? 'ett minutt igjen' : '$m minutter igjen';
}

/// Beskjeder etter 25, 50 og 75 % og 5 minutter før slutt. Tom for styrkeøkter.
/// Faller 5-minuttersbeskjeden nær en av de andre (innen ett minutt), slås de sammen.
List<Milestone> milestonesFor(Session s, List<WorkoutStep> steps) {
  if (!isWalk(s)) return const [];
  final total = totalSeconds(steps);
  if (total < 4 * 60) return const [];
  final ms = <Milestone>[
    Milestone((total * 0.25).round(), 'En firedel er gjort. ${_minIgjen(total - (total * 0.25).round())}.'),
    Milestone((total * 0.5).round(), 'Halvveis! ${_minIgjen(total - (total * 0.5).round())}.'),
    Milestone((total * 0.75).round(), 'Tre firedeler er gjort. ${_minIgjen(total - (total * 0.75).round())}.'),
  ];
  final five = total - 300;
  if (five > 60 && ms.every((m) => (m.atSec - five).abs() >= 60)) {
    ms.add(Milestone(five, 'Fem minutter igjen. Snart i mål!'));
  }
  ms.sort((a, b) => a.atSec.compareTo(b.atSec));
  return ms;
}

const finishSpeech = 'Økta er ferdig. Bra jobba!';
