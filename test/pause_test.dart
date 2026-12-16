import 'package:flutter_test/flutter_test.dart';
import 'package:treningsplan/exercises.dart';
import 'package:treningsplan/models.dart';
import 'package:treningsplan/plan_generator.dart';
import 'package:treningsplan/workout_steps.dart';

import 'plan_test.dart' show hansProfil, allSessions;

void main() {
  final sessions = allSessions(generatePlan(hansProfil()));

  test('hver pause i styrkeøkter viser øvelsen som kommer etterpå', () {
    for (final t in [SessionType.styrkeA, SessionType.styrkeB]) {
      final s = sessions.firstWhere((x) => x.type == t);
      final steps = stepsFor(s, profile: hansProfil());
      final rests = [for (var i = 0; i < steps.length; i++) if (steps[i].isRest) i];
      expect(rests, isNotEmpty);
      for (final i in rests) {
        final n = nextExerciseAfterRest(steps, i);
        expect(n, same(steps[i + 1]), reason: '$t steg $i');
        expect(steps[i].speech, contains(exercises[n!.exerciseId]!.name));
      }
      // Ikke-pauser gir ingen «neste øvelse».
      expect(nextExerciseAfterRest(steps, 0), isNull);
      expect(nextExerciseAfterRest(steps, steps.length - 1), isNull);
    }
  });

  test('pauser i motbakkeintervaller viser ikke øvelsespanel', () {
    final s = sessions.firstWhere((x) => x.type == SessionType.motbakke);
    final steps = stepsFor(s);
    for (var i = 0; i < steps.length; i++) {
      expect(nextExerciseAfterRest(steps, i), isNull);
    }
  });

  test('instruks deles i punkter for alle øvelser', () {
    expect(cuePoints('Bøy i hoften. Trekk opp, senk rolig.'), ['Bøy i hoften', 'Trekk opp, senk rolig']);
    for (final ex in exercises.values) {
      final pts = cuePoints(ex.cue);
      expect(pts, isNotEmpty, reason: ex.id);
      expect(pts.every((p) => p.length > 3), isTrue, reason: ex.id);
    }
  });
}
