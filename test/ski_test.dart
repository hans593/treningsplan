import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treningsplan/models.dart';
import 'package:treningsplan/plan_generator.dart';
import 'package:treningsplan/state.dart';
import 'package:treningsplan/watch_import.dart';
import 'package:treningsplan/workout_steps.dart';

import 'plan_test.dart' show hansProfil, allSessions;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Ski i planen', () {
    test('med Langrenn går kondisjonsøktene på ski i des–mars, ikke i april', () {
      final weeks = generatePlan(hansProfil(ski: true));
      for (final s in allSessions(weeks)) {
        if (s.category == Category.styrke) {
          expect(s.ski, isFalse);
        } else {
          expect(s.ski, isSkiSeason(s.date), reason: '${s.title} ${s.date}');
        }
      }
      final titles = allSessions(weeks).where((s) => s.ski).map((s) => s.title).toSet();
      expect(titles, containsAll(['Langtur på ski', 'Motbakkeintervaller på ski']));
    });

    test('uten Langrenn er ingen økter på ski', () {
      expect(allSessions(generatePlan(hansProfil())).any((s) => s.ski), isFalse);
    });

    test('ski endrer ikke belastning – trygghetsreglene holder', () {
      final a = generatePlan(hansProfil(ski: true));
      final b = generatePlan(hansProfil());
      for (var i = 0; i < a.length; i++) {
        expect(a[i].plannedLoad, b[i].plannedLoad);
      }
      expect(safetyViolations(a, startDate: hansProfil().startDate), isEmpty);
    });

    test('bytt enkeltøkt mellom ski og til fots, og valget overlever ny utregning', () {
      final now = DateTime(2026, 12, 1);
      final app = AppState(clock: () => now);
      app.createPlan(hansProfil(ski: true));
      final s = allSessions(app.weeks).firstWhere((s) => s.type == SessionType.langtur && s.date.isAfter(now));
      final load = s.load;
      app.setSessionSki(s, false);
      expect(s.ski, isFalse);
      expect(s.title, 'Langtur – rask gange');
      expect(s.load, load);
      regenerateFrom(app.profile!, app.weeks, 0, progressionDelta: 0);
      final again = allSessions(app.weeks).firstWhere((x) => x.id == s.id);
      expect(again.ski, isFalse);
      app.setSessionSki(again, true);
      expect(again.title, 'Langtur på ski');
    });

    test('styrke og gjennomførte økter kan ikke byttes til ski', () {
      final now = DateTime(2026, 12, 1);
      final app = AppState(clock: () => now);
      app.createPlan(hansProfil());
      final st = allSessions(app.weeks).firstWhere((s) => s.category == Category.styrke);
      app.setSessionSki(st, true);
      expect(st.ski, isFalse);
      final done = allSessions(app.weeks).firstWhere((s) => s.type == SessionType.langtur);
      app.markDone(done);
      app.setSessionSki(done, true);
      expect(done.ski, isFalse);
    });

    test('lettere i dag på ski blir rolig skitur', () {
      final s = allSessions(generatePlan(hansProfil(ski: true))).firstWhere((s) => s.type == SessionType.motbakke && s.ski);
      applyEase(s, Ease.rolig);
      expect(s.title, 'Rolig skitur (lettere i dag)');
      expect(s.effort, Effort.lett);
    });

    test('Langrenn slått på underveis gjelder også resten av inneværende uke', () {
      var now = DateTime(2026, 12, 1);
      final app = AppState(clock: () => now);
      app.createPlan(hansProfil());
      now = DateTime(2026, 12, 15);
      for (final s in allSessions(app.weeks).where((s) => s.date.isBefore(now))) {
        s.status = SessionStatus.fullfort;
      }
      app.adjustPlan(hansProfil(ski: true));
      final rest = allSessions(app.weeks).where((s) => !s.date.isBefore(now) && s.category == Category.kondisjon && isSkiSeason(s.date));
      expect(rest, isNotEmpty);
      expect(rest.every((s) => s.ski), isTrue);
      expect(allSessions(app.weeks).where((s) => s.date.isBefore(now)).any((s) => s.ski), isFalse);
    });

    test('lagres og leses inn igjen', () {
      final s = allSessions(generatePlan(hansProfil(ski: true))).firstWhere((s) => s.ski);
      expect(Session.fromJson(s.toJson()).ski, isTrue);
      final p = Profile.fromJson(hansProfil(ski: true).toJson());
      expect(p.has(Activity.ski), isTrue);
    });

    test('guidet skiøkt har ski-tekst', () {
      final s = allSessions(generatePlan(hansProfil(ski: true))).firstWhere((s) => s.type == SessionType.motbakke && s.ski);
      final steps = stepsFor(s);
      expect(steps.any((st) => st.subtitle.contains('Diagonalgang')), isTrue);
    });
  });

  group('Ski fra klokka', () {
    test('skiøkt fra klokka krysser av planlagt tur og gjør den til skiøkt', () {
      final now = DateTime(2026, 12, 16, 20);
      final app = AppState(clock: () => now);
      app.createPlan(hansProfil());
      final s = allSessions(app.weeks).firstWhere((s) => s.date == DateTime(2026, 12, 16));
      expect(s.category, Category.kondisjon);
      final start = DateTime(2026, 12, 16, 12);
      applyWorkouts(app, [
        ImportedWorkout(
            id: 'ski1', start: start, end: start.add(Duration(minutes: s.minutes)), activity: WatchActivity.ski, avgHr: 120, maxHr: 135),
      ]);
      expect(s.status, SessionStatus.fullfort);
      expect(s.ski, isTrue);
      expect(s.title, 'Langtur på ski');
    });

    test('høy makspuls på ski tolkes som intervaller', () {
      final start = DateTime(2026, 12, 3, 12);
      final w = ImportedWorkout(
          id: 'x', start: start, end: start.add(const Duration(minutes: 45)), activity: WatchActivity.ski, avgHr: 110, maxHr: 150);
      expect(effortFor(w, 67), Effort.hard);
    });
  });
}
