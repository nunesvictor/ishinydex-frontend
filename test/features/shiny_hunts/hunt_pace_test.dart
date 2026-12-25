import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/features/shiny_hunts/domain/hunt_pace.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';

void main() {
  final t0 = DateTime(2026, 12, 23, 10);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  group('HuntPace', () {
    test('começa no primeiro +1 e mede os passos depois dele', () {
      final pace = HuntPace()..observe(100, t0);
      expect(pace.elapsed(at(60)), isNull);
      expect(pace.perHour(at(60)), isNull);
      // A mesma contagem não muda nada.
      pace
        ..observe(100, at(5))
        ..observe(101, at(10));
      expect(pace.elapsed(at(70)), const Duration(minutes: 1));
      pace
        ..observe(102, at(20))
        ..observe(103, at(30));
      // Dois passos: ainda medindo.
      expect(pace.perHour(at(40)), isNull);
      pace.observe(104, at(36));
      // Três passos, mas menos de 30 s.
      expect(pace.perHour(at(36)), isNull);
      // Três passos em 36 s: 300 por hora.
      expect(pace.perHour(at(46)), closeTo(300, 0.001));
    });

    test('o −1 depois do começo segue; abaixo da base, recomeça', () {
      final pace = HuntPace()
        ..observe(10, t0)
        ..observe(11, at(1))
        ..observe(12, at(2))
        ..observe(11, at(3));
      expect(pace.elapsed(at(3)), const Duration(seconds: 2));
      pace.observe(10, at(4));
      expect(pace.elapsed(at(4)), isNull);
      // O próximo +1 liga o relógio de novo.
      pace.observe(11, at(5));
      expect(pace.elapsed(at(6)), const Duration(seconds: 1));
    });

    test('o −1 antes de começar e o salto grande não são ritmo', () {
      final pace = HuntPace()
        ..observe(10, t0)
        ..observe(9, at(1));
      expect(pace.elapsed(at(2)), isNull);
      pace
        ..observe(10, at(2))
        ..observe(10 + HuntPace.maxStep + 1, at(3));
      expect(pace.elapsed(at(4)), isNull);
      // O segurar grava de uma vez até o limite.
      pace.observe(10 + 2 * HuntPace.maxStep + 1, at(5));
      expect(pace.elapsed(at(6)), const Duration(seconds: 1));
    });
  });

  group('nextOddsMarks', () {
    const flat = OddsRule(
      method: 'm',
      versions: {},
      kind: OddsKind.chance,
      odds: 100,
    );

    test('sem cadeia: a conta direta, sempre as três próximas', () {
      const p = 1 / 100;
      final perOne = -log(1 - p);
      var marks = nextOddsMarks(
        const ShinyHunt(id: 1, form: 1),
        flat,
        hasCharm: false,
      );
      expect(marks.map((m) => m.multiple), [1, 2, 3]);
      expect(marks.first.steps, (1 / perOne).ceil());
      // Já passou de 1×: 2×, 3× e 4×.
      final past = const ShinyHunt(
        id: 1,
        form: 1,
      ).withCount(flat, 150, hasCharm: false);
      marks = nextOddsMarks(past, flat, hasCharm: false);
      expect(marks.map((m) => m.multiple), [2, 3, 4]);
      expect(marks.first.steps, ((2 - 150 * perOne) / perOne).ceil());
    });

    test('chance zero: nenhuma marca chega; chance certa: um passo', () {
      const never = OddsRule(
        method: 'm',
        versions: {},
        kind: OddsKind.rolls,
        rolls: 0,
      );
      expect(
        nextOddsMarks(
          const ShinyHunt(id: 1, form: 1),
          never,
          hasCharm: false,
        ).map((m) => m.steps),
        [null, null, null],
      );
      const always = OddsRule(
        method: 'm',
        versions: {},
        kind: OddsKind.chance,
        odds: 1,
      );
      expect(
        nextOddsMarks(
          const ShinyHunt(id: 1, form: 1),
          always,
          hasCharm: false,
        ).map((m) => m.steps),
        [1, 1, 1],
      );
      // O shiny já é certo: não há próxima marca.
      expect(
        nextOddsMarks(
          const ShinyHunt(id: 1, form: 1, count: 1, miss: 0),
          always,
          hasCharm: false,
        ),
        isEmpty,
      );
    });

    test('cadeia: a chance anda com ela, e volta a 0 no limite', () {
      const sos = OddsRule(
        method: 'sos',
        versions: {},
        kind: OddsKind.chance,
        odds: 1000,
        steps: [ChainStep(0, odds: 1000), ChainStep(2, odds: 10)],
        resetAfter: 3,
      );
      // Passo a passo, como o +1: o mesmo múltiplo do avanço.
      const start = ShinyHunt(id: 1, form: 1);
      final marks = nextOddsMarks(start, sos, hasCharm: false);
      expect(marks.map((m) => m.multiple), [1, 2, 3]);
      for (final mark in marks) {
        final steps = mark.steps!;
        expect(
          start
              .advanced(sos, steps, hasCharm: false)
              .multiple(sos, hasCharm: false),
          greaterThanOrEqualTo(mark.multiple),
        );
        expect(
          start
              .advanced(sos, steps - 1, hasCharm: false)
              .multiple(sos, hasCharm: false),
          lessThan(mark.multiple),
        );
      }
      // Longe demais: para no limite.
      expect(
        nextOddsMarks(
          start,
          sos,
          hasCharm: false,
          limit: 10,
        ).map((m) => m.steps),
        [null, null, null],
      );
    });

    test('o Search Level que acompanha a contagem anda junto', () {
      const dexnav = OddsRule(
        method: 'dexnav',
        versions: {},
        kind: OddsKind.dexnav,
        modifiers: [
          OddsModifier(
            id: 'searchLevel',
            label: 'Search Level',
            min: 0,
            max: 999,
            followsCount: true,
          ),
        ],
      );
      const start = ShinyHunt(id: 1, form: 1);
      final first = nextOddsMarks(start, dexnav, hasCharm: true).first;
      final steps = first.steps!;
      expect(
        start
            .advanced(dexnav, steps, hasCharm: true)
            .multiple(dexnav, hasCharm: true),
        greaterThanOrEqualTo(1),
      );
      expect(
        start
            .advanced(dexnav, steps - 1, hasCharm: true)
            .multiple(dexnav, hasCharm: true),
        lessThan(1),
      );
    });
  });

  group('pausas (#479)', () {
    final t0 = DateTime(2026, 12, 24, 20);
    DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

    HuntPace started() {
      final pace = HuntPace();
      for (var i = 0; i <= 4; i++) {
        pace.observe(10 + i, at(i * 10));
      }
      return pace;
    }

    test('saída curta do app: o tempo fora não conta', () {
      final pace = started();
      // 3 passos em 30 s (do primeiro +1, aos 10 s, até os 40 s).
      expect(pace.perHour(at(40)), 360);
      pace
        ..hide(at(40))
        ..hide(at(50))
        ..resume(at(40 + 240));
      expect(pace.elapsed(at(280)), const Duration(seconds: 30));
      expect(pace.perHour(at(280)), 360);
      // Sem ter ido para o fundo, a volta não muda nada.
      pace.resume(at(300));
      expect(pace.elapsed(at(300)), const Duration(seconds: 50));
    });

    test('mais de 5 min fora do app: sessão nova', () {
      final pace = started()
        ..hide(at(40))
        ..resume(at(40 + 6 * 60));
      expect(pace.elapsed(at(400)), isNull);
      expect(pace.perHour(at(400)), isNull);
      // O próximo +1 começa outra sessão, com a contagem de base.
      pace.observe(15, at(410));
      expect(pace.elapsed(at(420)), const Duration(seconds: 10));
      for (var i = 1; i <= 3; i++) {
        pace.observe(15 + i, at(410 + i * 10));
      }
      expect(pace.perHour(at(440)), 360);
    });

    test('mais de 5 min sem +1 com o app aberto: sessão nova', () {
      final pace = started();
      expect(pace.elapsed(at(40 + 5 * 60)), isNotNull);
      expect(pace.elapsed(at(41 + 5 * 60)), isNull);
      const later = 40 + 10 * 60;
      pace.observe(15, at(later));
      expect(pace.elapsed(at(later + 30)), const Duration(seconds: 30));
      expect(pace.perHour(at(later + 30)), isNull);
    });

    test('voltar sem sessão não faz nada', () {
      final pace = HuntPace()
        ..hide(at(0))
        ..resume(at(10));
      expect(pace.elapsed(at(10)), isNull);
    });
  });
}
