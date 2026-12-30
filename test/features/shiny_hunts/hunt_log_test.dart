import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/shiny_hunts/domain/hunt_log.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';

HuntEvent _tap(DateTime at, [int value = 1]) =>
    (at: at, value: value, kind: HuntLogKind.count);

/// O registro das sessões e o resumo (#508).
void main() {
  final day = DateTime(2026, 12, 29, 20);

  group('HuntStats', () {
    test('sessões separadas por mais de 30 min; o tempo e o ritmo', () {
      final stats = HuntStats.of([
        // Fora de ordem: o resumo ordena.
        _tap(day.add(const Duration(minutes: 2))),
        _tap(day),
        _tap(day.add(const Duration(minutes: 1))),
        // 30 min depois do último: a mesma sessão.
        _tap(day.add(const Duration(minutes: 32))),
        // Mais de 30 min: outra, de um toque só (sem tempo).
        _tap(day.add(const Duration(minutes: 63)), 2),
        // Outro dia, com um −1.
        _tap(DateTime(2026, 12, 30, 9)),
        _tap(DateTime(2026, 12, 30, 9, 0, 30), -1),
      ], now: DateTime(2026, 12, 30, 12));
      expect(stats.sessions, hasLength(3));
      // 32 min do primeiro ao último, mais o intervalo médio (32 ÷ 3).
      expect(
        stats.sessions.first.active,
        const Duration(minutes: 42, seconds: 40),
      );
      expect(stats.sessions.first.count, 4);
      expect(stats.sessions[1].active, Duration.zero);
      expect(stats.sessions[2].active, const Duration(minutes: 1));
      expect(stats.active, const Duration(minutes: 43, seconds: 40));
      expect(stats.days, 2);
      expect(stats.perDay, {
        DateTime(2026, 12, 29): 6,
        DateTime(2026, 12, 30): 0,
      });
      expect(stats.daySessions[DateTime(2026, 12, 29)], hasLength(2));
      expect(stats.bestDay?.key, DateTime(2026, 12, 29));
      expect(stats.perHour, closeTo(6 / (2620 / 3600), 1e-9));
      // A última foi há mais de 30 min: sem sessão de agora.
      expect(stats.current, isNull);
      expect(stats.isEmpty, isFalse);
    });

    test('a sessão de agora, e os últimos dias com zeros', () {
      final now = DateTime(2026, 12, 30, 10, 20);
      final stats = HuntStats.of([
        _tap(DateTime(2026, 12, 30, 10)),
        _tap(DateTime(2026, 12, 30, 10, 10)),
        _tap(DateTime(2026, 12, 27, 10), 3),
        _tap(DateTime(2026, 12, 26, 10), -2),
      ], now: now);
      expect(stats.current?.count, 2);
      expect(stats.current?.active, const Duration(minutes: 20));
      expect(stats.lastDays(now, 5), [
        (day: DateTime(2026, 12, 26), value: 0),
        (day: DateTime(2026, 12, 27), value: 3),
        (day: DateTime(2026, 12, 28), value: 0),
        (day: DateTime(2026, 12, 29), value: 0),
        (day: DateTime(2026, 12, 30), value: 2),
      ]);
    });

    test('o cronômetro: trechos, o que roda e a parada sem início', () {
      final now = DateTime(2026, 12, 30, 12);
      final stats = HuntStats.of([
        (at: day, value: 0, kind: HuntLogKind.start),
        (
          at: day.add(const Duration(hours: 1)),
          value: 0,
          kind: HuntLogKind.stop,
        ),
        // Uma parada sem início (o início ficou noutro aparelho): nada.
        (
          at: day.add(const Duration(hours: 2)),
          value: 0,
          kind: HuntLogKind.stop,
        ),
        (
          at: now.subtract(const Duration(minutes: 15)),
          value: 0,
          kind: HuntLogKind.start,
        ),
      ], now: now);
      expect(stats.sessions, hasLength(2));
      expect(stats.active, const Duration(minutes: 75));
      expect(stats.current?.active, const Duration(minutes: 15));
      expect(stats.days, 2);
      expect(stats.perHour, isNull);
      expect(stats.bestDay, isNull);
    });

    test('vazio', () {
      final stats = HuntStats.of(const [], now: day);
      expect(stats.isEmpty, isTrue);
      expect(stats.active, Duration.zero);
      expect(stats.perHour, isNull);
      expect(stats.current, isNull);
    });
  });

  group('toRecord com o resumo', () {
    test('contagem: os dias com o quanto andou', () {
      final stats = HuntStats.of([
        _tap(day),
        _tap(day.add(const Duration(minutes: 10))),
        _tap(DateTime(2026, 12, 30, 9), 3),
      ], now: day);
      final record = const ShinyHunt(
        id: 1,
        form: 1,
        count: 5,
      ).toRecord(day, stats: stats);
      expect(record.activeSeconds, 20 * 60);
      expect(record.sessions, 2);
      expect(record.perDay, {'2026-12-29': 2, '2026-12-30': 3});
      // Sem ações, sem resumo.
      final none = const ShinyHunt(
        id: 1,
        form: 1,
      ).toRecord(day, stats: HuntStats.of(const [], now: day));
      expect(none.perDay, isNull);
      expect(none.sessions, isNull);
      expect(none.activeSeconds, isNull);
    });

    test('em horas: os minutos do cronômetro por dia', () {
      final stats = HuntStats.of([
        (at: day, value: 0, kind: HuntLogKind.start),
        (
          at: day.add(const Duration(minutes: 90)),
          value: 0,
          kind: HuntLogKind.stop,
        ),
      ], now: day);
      final record = const ShinyHunt(
        id: 1,
        form: 1,
        unit: 'hours',
        accumulatedSeconds: 5400,
      ).toRecord(day, stats: stats);
      expect(record.perDay, {'2026-12-29': 90});
      expect(record.activeSeconds, 5400);
    });
  });

  group('o backend local', () {
    late FakeBackend backend;
    setUp(() => backend = FakeBackend.seeded());

    test('anota o que andou, o cronômetro; criar não conta', () async {
      final created = await backend.saveShinyHunt(
        const ShinyHunt(id: 0, form: 1, count: 50),
        at: day,
      );
      expect(backend.huntEvents(created.id), isEmpty);
      final later = day.add(const Duration(minutes: 5));
      final h = await backend.saveShinyHunt(
        created.copyWith(count: 52),
        at: later,
      );
      // Um toque anterior (dos Atalhos) entra antes, no mesmo dia.
      await backend.saveShinyHunt(h.copyWith(count: 53), at: day);
      expect(backend.huntEvents(h.id).map((e) => (e.at, e.value)), [
        (day, 1),
        (later, 2),
      ]);
      // Sem mudar a contagem, nada.
      await backend.saveShinyHunt(h.copyWith(count: 53, paused: true));
      expect(backend.huntEvents(h.id), hasLength(2));

      final timed = await backend.saveShinyHunt(
        ShinyHunt(id: 0, form: 4, unit: 'hours', runningSince: day),
      );
      await backend.saveShinyHunt(
        timed.copyWith(runningSince: null, accumulatedSeconds: 600, count: 9),
        at: day.add(const Duration(minutes: 10)),
      );
      expect(backend.huntEvents(timed.id).map((e) => e.kind), [
        HuntLogKind.start,
        HuntLogKind.stop,
      ]);
      // Sem horário, agora.
      backend.now = () => day.add(const Duration(days: 1));
      await backend.saveShinyHunt(h.copyWith(count: 60));
      expect(
        backend.huntEvents(h.id).map((e) => e.at),
        contains(day.add(const Duration(days: 1))),
      );

      final records = backend.records['huntLogs']!;
      expect(records, hasLength(3));
      final first = records.firstWhere((r) => r['day'] == '2026-12-29');
      expect(first['events'], [
        [20 * 3600, 1],
        [20 * 3600 + 300, 2],
      ]);
      expect(records.firstWhere((r) => r['hunt'] == timed.id)['events'], [
        [20 * 3600, 0, 1],
        [20 * 3600 + 600, 0, 2],
      ]);

      // Volta pelo arquivo.
      final copy = FakeBackend.seeded()..replaceRecords(backend.records);
      expect(copy.huntEvents(h.id), hasLength(3));
      expect(copy.huntEvents(timed.id).last.kind, HuntLogKind.stop);

      // Apagar a caçada apaga o registro.
      await backend.deleteShinyHunt(h.id);
      expect(backend.huntEvents(h.id), isEmpty);
      expect(backend.records['huntLogs'], hasLength(1));
    });

    test('registro de caçada que sumiu sai; o de órfã fica guardado', () {
      final records = FakeBackend.seeded().records;
      records['shinyHunts'] = [
        {
          'id': 7,
          'form': 999999,
          'paused': false,
          'save': null,
          'method': null,
          'unit': 'encounters',
          'count': 1,
          'accumulatedSeconds': 0,
          'runningSince': null,
          'startedAt': null,
          'pausedAt': null,
        },
      ];
      records['huntLogs'] = [
        {
          'id': 1,
          'hunt': 7,
          'day': '2026-12-29',
          'events': [
            [0, 1],
          ],
        },
        {
          'id': 2,
          'hunt': 8,
          'day': '2026-12-29',
          'events': [
            [0, 1],
          ],
        },
      ];
      final backend = FakeBackend.seeded()..replaceRecords(records);
      expect(backend.records['huntLogs']!.map((r) => r['id']), [1]);
    });

    test('o resumo no espécime volta pelo arquivo', () async {
      final records = FakeBackend.seeded().records;
      final specimen = records['specimens']!.first;
      specimen['hunt'] = {
        'method': null,
        'count': 10,
        'unit': 'encounters',
        'startedAt': null,
        'postUrl': null,
        'activeSeconds': 3600,
        'sessions': 2,
        'perDay': {'2026-12-29': 10},
      };
      final backend = FakeBackend.seeded()..replaceRecords(records);
      final hunt = (await backend.fetchSpecimen(specimen['id'] as int)).hunt!;
      expect(hunt.activeSeconds, 3600);
      expect(hunt.sessions, 2);
      expect(hunt.perDay, {'2026-12-29': 10});
      final back = backend.records['specimens']!.firstWhere(
        (s) => s['id'] == specimen['id'],
      );
      expect((back['hunt'] as Map)['perDay'], {'2026-12-29': 10});
    });
  });
}
