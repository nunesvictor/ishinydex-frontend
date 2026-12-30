import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_card.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_sessions.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/hunt_record_card.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';

/// As sessões nos detalhes da caçada e o resumo no espécime (#508).
void main() {
  final now = DateTime(2026, 12, 30, 10, 20);
  late FakeBackend backend;

  setUp(() => backend = FakeBackend.seeded());

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Locale locale = portuguese,
    Size size = compactSize,
  }) => pumpWidgetApp(
    tester,
    child,
    locale: locale,
    size: size,
    hunts: backend,
    overrides: [
      fakeBackendProvider.overrideWithValue(backend),
      clockProvider.overrideWithValue(() => now),
      shinyMethodsProvider.overrideWithValue(
        (_, {fromGo = false, formId}) => const [],
      ),
    ],
  );

  /// Uma caçada com toques hoje (a sessão de agora), ontem e em 20/dez.
  Future<ShinyHunt> counted() async {
    var h = await backend.saveShinyHunt(
      const ShinyHunt(id: 0, form: 1, count: 100),
    );
    Future<void> tap(DateTime at, [int value = 1]) async => h = await backend
        .saveShinyHunt(h.copyWith(count: h.count + value), at: at);
    await tap(DateTime(2026, 12, 20, 21), 30);
    await tap(DateTime(2026, 12, 29, 20));
    await tap(DateTime(2026, 12, 29, 20, 30));
    await tap(DateTime(2026, 12, 30, 10));
    await tap(DateTime(2026, 12, 30, 10, 10));
    return h;
  }

  Widget details(ShinyHunt hunt) => Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showHuntDetails(context, hunt),
        child: const Text('abrir'),
      ),
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('hunt-sessions')));
    await tester.pumpAndSettle();
  }

  for (final size in [compactSize, expandedSize]) {
    testWidgets('detalhes: tempo, dias, sessões, agora, barras e dias '
        '(${size.width.toInt()} px)', (tester) async {
      final h = await counted();
      await pump(tester, details(h), size: size);
      await open(tester);
      // Ontem, 2 toques com 30 min entre eles: 30 + 30 (o último encontro
      // também levou tempo); hoje, 10 + 10.
      expect(find.text('1 h 20 min'), findsOne);
      expect(find.text('tempo ativo'), findsOne);
      expect(find.text('3'), findsWidgets);
      expect(find.text('dias caçados'), findsOne);
      expect(find.text('sessões'), findsOne);
      expect(find.text('Agora'), findsOne);
      expect(find.text('Sessão de 20 min · 2 encontros · 6/h'), findsOne);
      expect(find.byKey(const ValueKey('hunt-session-bars')), findsOne);
      expect(find.text('Hoje'), findsOne);
      expect(find.text('1 sessão · 20 min · 2 encontros'), findsOne);
      expect(find.text('Ontem'), findsOne);
      expect(find.text('20 de dez.'), findsOne);
      // Um toque sozinho não soma tempo.
      expect(find.text('1 sessão · 30 encontros'), findsOne);
      expect(find.text('1 sessão · 1 h · 2 encontros'), findsOne);
    });
  }

  testWidgets('detalhes: sem nada ainda; no cronômetro, sem barras', (
    tester,
  ) async {
    final empty = await backend.saveShinyHunt(
      const ShinyHunt(id: 0, form: 1, count: 3),
    );
    await pump(tester, details(empty));
    await open(tester);
    expect(find.text('As sessões aparecem a partir do próximo +1.'), findsOne);

    final timed = await backend.saveShinyHunt(
      ShinyHunt(
        id: 0,
        form: 4,
        unit: 'hours',
        runningSince: now.subtract(const Duration(minutes: 40)),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await pump(tester, details(timed));
    await open(tester);
    expect(find.text('Sessão de 40 min'), findsOne);
    expect(find.byKey(const ValueKey('hunt-session-bars')), findsNothing);
    expect(find.text('1 sessão · 40 min'), findsOne);
  });

  testWidgets('detalhes em inglês', (tester) async {
    final h = await counted();
    await pump(tester, details(h), locale: english);
    await open(tester);
    expect(find.text('Sessions'), findsOne);
    expect(find.text('active time'), findsOne);
    expect(find.text('days hunted'), findsOne);
    expect(find.text('sessions'), findsOne);
    expect(find.text('Now'), findsOne);
    expect(find.text('20 min session · 2 encounters · 6/h'), findsOne);
    expect(find.text('Last 14 days'), findsOne);
    expect(find.text('Today'), findsOne);
    expect(find.text('Yesterday'), findsOne);
    expect(find.text('1 session · 20 min · 2 encounters'), findsOne);
  });

  testWidgets('detalhes em inglês: sem nada ainda', (tester) async {
    final h = await backend.saveShinyHunt(const ShinyHunt(id: 0, form: 1));
    await pump(tester, details(h), locale: english);
    await open(tester);
    expect(find.text('Sessions show up from the next +1.'), findsOne);
  });

  const record = HuntRecord(
    count: 2140,
    unit: 'encounters',
    activeSeconds: 7200,
    sessions: 3,
    perDay: {'2026-12-29': 1500, '2026-12-28': 640, '2026-12-27': 0},
  );

  testWidgets('espécime: o resumo e os dias', (tester) async {
    await pump(tester, const Scaffold(body: HuntRecordCard(hunt: record)));
    expect(find.text('Como foi a caçada'), findsOne);
    expect(
      find.text(
        'Caçou em 3 dias, em 3 sessões, com 2 h de tempo ativo. Em média, '
        '1.070 encontros por hora. O melhor dia foi 29 de dez., com 1.500 '
        'encontros.',
      ),
      findsOne,
    );
    expect(find.text('28 de dez.'), findsNothing);
    await tester.tap(find.text('Ver por dia'));
    await tester.pumpAndSettle();
    expect(find.text('28 de dez.'), findsOne);
    expect(find.text('640 encontros'), findsOne);
    await tester.tap(find.text('Esconder os dias'));
    await tester.pumpAndSettle();
    expect(find.text('28 de dez.'), findsNothing);
  });

  testWidgets('espécime: em horas, sem ritmo nem melhor dia; sem resumo, '
      'nada', (tester) async {
    await pump(
      tester,
      const Scaffold(
        body: Column(
          children: [
            HuntRecordCard(
              hunt: HuntRecord(
                count: 90,
                unit: 'hours',
                activeSeconds: 5400,
                sessions: 1,
                perDay: {'2026-12-29': 90},
              ),
            ),
            HuntRecordCard(hunt: HuntRecord(count: 5, unit: 'encounters')),
          ],
        ),
      ),
    );
    expect(
      find.text('Caçou em 1 dia, em 1 sessão, com 1 h 30 min de tempo ativo.'),
      findsOne,
    );
    expect(find.byType(HuntSummary), findsOne);
    await tester.tap(find.text('Ver por dia'));
    await tester.pumpAndSettle();
    // A contagem do registro e a do dia.
    expect(find.text('1 h 30 min'), findsNWidgets(2));
  });

  testWidgets('espécime em inglês', (tester) async {
    await pump(
      tester,
      const Scaffold(body: HuntRecordCard(hunt: record)),
      locale: english,
    );
    expect(find.text('How the hunt went'), findsOne);
    expect(
      find.text(
        'Hunted on 3 days, in 3 sessions, with 2 h of active time. On '
        'average, 1,070 encounters per hour. The best day was Dec 29, with '
        '1,500 encounters.',
      ),
      findsOne,
    );
    await tester.tap(find.text('See by day'));
    await tester.pumpAndSettle();
    expect(find.text('Hide the days'), findsOne);
  });

  testWidgets('o fim da caçada leva o resumo ao espécime', (tester) async {
    final h = await counted();
    final container = createContainer(
      overrides: [
        fakeBackendProvider.overrideWithValue(backend),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    final stats = container.read(huntStatsProvider(h.id));
    final record = h.toRecord(now, stats: stats);
    expect(record.sessions, 3);
    expect(record.perDay, {'2026-12-20': 30, '2026-12-29': 2, '2026-12-30': 2});
  });
}
