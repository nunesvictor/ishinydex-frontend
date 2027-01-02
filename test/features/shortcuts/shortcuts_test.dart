import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/data/hunt_cooldown_storage.dart';
import 'package:ishinydex/features/shiny_hunts/data/last_hunt_storage.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_focus_page.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/shortcuts/data/shortcuts_storage.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:ishinydex/features/shortcuts/presentation/shortcuts_settings_page.dart';
import 'package:ishinydex/features/shortcuts/shortcuts_providers.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_form_page.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';
import 'fake_native_shortcuts.dart';

/// Um backend que recusa gravar caçadas.
class _Refusing extends FakeBackend {
  @override
  Future<ShinyHunt> saveShinyHunt(ShinyHunt hunt, {DateTime? at}) async =>
      throw const NotFoundFailure();
}

void main() {
  late FakeBackend backend;
  late FakeNativeShortcuts native;
  late InMemoryShortcutsStorage storage;
  late InMemoryLastHuntStorage last;
  late List<String> links;

  setUp(() {
    backend = FakeBackend.seeded();
    native = FakeNativeShortcuts();
    storage = InMemoryShortcutsStorage();
    last = InMemoryLastHuntStorage();
    links = [];
  });

  Future<ShinyHunt> hunt(
    int form, {
    int count = 10,
    String unit = 'encounters',
  }) => backend.saveShinyHunt(
    ShinyHunt(id: 0, form: form, count: count, unit: unit),
  );

  Future<int> countOf(int id) async =>
      (await backend.fetchShinyHunts()).firstWhere((h) => h.id == id).count;

  Future<void> pump(
    WidgetTester tester, {
    Size size = expandedSize,
    List<ShinyMethod> methods = const [],
  }) => pumpFullApp(
    tester,
    size: size,
    backend: backend,
    overrides: [
      nativeShortcutsProvider.overrideWithValue(native),
      shortcutsStorageProvider.overrideWithValue(storage),
      lastHuntStorageProvider.overrideWithValue(last),
      openLinkProvider.overrideWithValue(links.add),
      if (methods.isNotEmpty)
        shinyMethodsProvider.overrideWithValue(
          (_, {fromGo = false, formId}) => methods,
        ),
    ],
  );

  group('a cópia e as anotações (#494)', () {
    testWidgets('os toques entram no horário deles; a sobra, agora (#508)', (
      tester,
    ) async {
      final a = await hunt(1);
      final b = await hunt(4, count: 3);
      final morning = DateTime(2026, 12, 30, 8);
      // Dois toques em A (fora de ordem), e A tinha 1 a mais na soma (de
      // uma versão anterior); B só na soma.
      native
        ..taps = [
          (hunt: a.id, at: morning.add(const Duration(minutes: 1)), delta: 1),
          (hunt: a.id, at: morning, delta: 1),
          (hunt: 999, at: morning, delta: 1),
          (hunt: a.id, at: morning, delta: 0),
        ]
        ..deltas = {a.id: 3, b.id: 2, 999: 1};
      await pump(tester);

      expect(await countOf(a.id), 13);
      expect(await countOf(b.id), 5);
      final events = backend.huntEvents(a.id)
        ..sort((x, y) => x.at.compareTo(y.at));
      expect(events.map((e) => (e.at, e.value)).take(2), [
        (morning, 1),
        (morning.add(const Duration(minutes: 1)), 1),
      ]);
      expect(events, hasLength(3));
      expect(backend.huntEvents(b.id).single.value, 2);
    });

    testWidgets('ao abrir: aplica o que foi contado e manda a cópia', (
      tester,
    ) async {
      final a = await hunt(1);
      final b = await hunt(4, count: 3);
      final paused = await backend.saveShinyHunt(
        (await hunt(7)).copyWith(paused: true),
      );
      final timed = await hunt(25, unit: 'hours');
      native.deltas = {a.id: 2, b.id: 0, paused.id: 5, 999: 1};
      await pump(tester);

      expect(await countOf(a.id), 12);
      expect(await countOf(b.id), 3);
      expect(await countOf(paused.id), 10);
      final snapshot = native.published.last;
      expect(snapshot.hunts.map((h) => h.id), [a.id, b.id]);
      expect(snapshot.hunts.first.count, 12);
      expect(snapshot.hunts.first.unit, 'encontros');
      expect(snapshot.hunts.map((h) => h.id), isNot(contains(timed.id)));
      // O +1 do atalho faz dela a última usada.
      expect(snapshot.defaultHunt, a.id);
      expect(await last.read(), a.id);
      expect(snapshot.locale, 'pt');
      expect(snapshot.cooldown, Duration.zero);
      expect(snapshot.vibrate, isTrue);
      expect(snapshot.texts.counted, '{name}: {count} {unit}');
      expect(snapshot.texts.continueHunt, 'Continuar caçada');
      expect(snapshot.texts.found, 'Encontrei!');
      expect(snapshot.texts.hunts, 'Caçadas');

      // Mesma cópia, sem mandar de novo.
      final sent = native.published.length;
      await tester.pump();
      expect(native.published.length, sent);
    });

    testWidgets('o aviso do lado nativo e a volta ao app', (tester) async {
      final a = await hunt(1);
      await pump(tester);
      final takes = native.takes;

      native
        ..deltas = {a.id: 1}
        ..notify();
      await tester.pumpAndSettle();
      expect(await countOf(a.id), 11);
      expect(native.published.last.hunts.single.count, 11);

      native.deltas = {a.id: -1};
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(await countOf(a.id), 10);
      expect(native.takes, takes + 2);
    });

    test('caçada que não grava perde o que foi contado', () async {
      final refusing = _Refusing();
      final native = FakeNativeShortcuts()..deltas = {1: 1};
      final container = createContainer(
        overrides: [
          shinyHuntRepositoryProvider.overrideWithValue(refusing),
          nativeShortcutsProvider.overrideWithValue(native),
          huntCooldownStorageProvider.overrideWithValue(
            InMemoryHuntCooldownStorage(),
          ),
          lastHuntStorageProvider.overrideWithValue(InMemoryLastHuntStorage()),
          shinyHuntsProvider.overrideWith(
            (ref) async => [const ShinyHunt(id: 1, form: 1)],
          ),
        ],
      );
      native.launch = const OpenHunts();
      final launch = await container.read(shortcutsControllerProvider).drain();
      expect(launch, const OpenHunts());
    });

    testWidgets('para o widget: sprite shiny, odds e jogo (#485)', (
      tester,
    ) async {
      final ot = backend.addTrainer(
        name: 'Ash',
        trainerId: '1',
        version: 'scarlet',
      );
      final save = await backend.createSave(trainerId: ot);
      await backend.saveShinyHunt(
        ShinyHunt(id: 0, form: 1, save: save.id, method: 'random', count: 10),
      );
      await hunt(4);
      await pump(tester);
      await tester.pumpAndSettle();

      // A mais nova primeiro (#514).
      final [without, withSave] = native.published.last.hunts;
      expect(withSave.game, save.game);
      expect(withSave.sprite, contains('shiny'));
      expect(without.odds, isNull);
      expect(without.game, isNull);
    });

    test('as odds do widget: as do cartão; sem chance, nenhuma', () {
      OddsRule rule(int rolls) => OddsRule(
        method: 'm',
        versions: const {},
        kind: OddsKind.rolls,
        rolls: rolls,
        base: 100,
      );
      final snapshot = shortcutsSnapshot(
        hunts: const [
          ShinyHunt(id: 1, form: 1),
          ShinyHunt(id: 2, form: 2),
          ShinyHunt(id: 3, form: 3),
        ],
        settings: (fixedHunt: null, vibrate: true),
        lastHunt: null,
        cooldown: false,
        l10n: enText,
        oddsOf: (h) => switch (h.id) {
          1 => (rule: rule(1), hasCharm: false),
          2 => (rule: rule(0), hasCharm: false),
          _ => null,
        },
      );
      expect(snapshot.hunts.map((h) => h.odds), ['1/100', null, null]);
    });

    test('a cópia: nome, intervalo e a caçada escolhida', () {
      final snapshot = shortcutsSnapshot(
        hunts: const [
          ShinyHunt(id: 1, form: 1, count: 5),
          ShinyHunt(id: 2, form: 2, unit: 'eggs'),
        ],
        settings: (fixedHunt: 2, vibrate: false),
        lastHunt: 1,
        cooldown: true,
        l10n: enText,
      );
      expect(snapshot.hunts.first.name, 'Pokémon');
      expect(snapshot.hunts.last.unit, 'eggs');
      expect(snapshot.defaultHunt, 2);
      expect(snapshot.cooldown, HuntCooldown.duration);
      expect(snapshot.vibrate, isFalse);
      expect(snapshot.texts.wait, 'Too fast: the +1 interval is on.');
      expect(snapshot.texts.noHunt, 'No hunt in progress');
      expect(snapshot.texts.hunts, 'Hunts');
      expect(snapshot.texts.timerSession, 'this session');
      expect(snapshot.texts.timerSince, 'since');
      expect(snapshot.texts.stopTimer, 'Stop the timer');
      expect(snapshot.timer, isNull);
    });
  });

  group('o cronômetro na Live Activity (#496)', () {
    testWidgets('o que corre vai na cópia, com o jogo e o método', (
      tester,
    ) async {
      final ot = backend.addTrainer(
        name: 'Ash',
        trainerId: '1',
        version: 'scarlet',
      );
      final save = await backend.createSave(trainerId: ot);
      final session = DateTime.now().subtract(const Duration(minutes: 30));
      final timed = await backend.saveShinyHunt(
        ShinyHunt(
          id: 0,
          form: 1,
          unit: 'hours',
          save: save.id,
          method: 'random',
          accumulatedSeconds: 3600,
          runningSince: session,
        ),
      );
      await pump(
        tester,
        methods: const [
          ShinyMethod(
            id: 'random',
            label: 'Random encounters',
            units: ['encounters'],
            versions: {},
          ),
        ],
      );
      await tester.pumpAndSettle();

      final timer = native.published.last.timer!;
      expect(timer.id, timed.id);
      expect(timer.subtitle, '${save.game} · Random encounters');
      expect(timer.sprite, contains('shiny'));
      expect(timer.session, session);
      expect(timer.since, session.subtract(const Duration(hours: 1)));
      expect(native.published.last.texts.stopTimer, 'Parar o cronômetro');
    });

    test('só a por tempo ativa que corre; de duas, a mais recente', () {
      final now = DateTime(2027, 1, 2, 8);
      final timer = shortcutTimer([
        ShinyHunt(id: 1, form: 1, unit: 'hours', runningSince: now),
        ShinyHunt(
          id: 2,
          form: 2,
          unit: 'hours',
          runningSince: now.add(const Duration(minutes: 1)),
        ),
        ShinyHunt(
          id: 3,
          form: 3,
          unit: 'hours',
          paused: true,
          runningSince: now.add(const Duration(minutes: 2)),
        ),
        ShinyHunt(id: 4, form: 4, runningSince: now),
        const ShinyHunt(id: 5, form: 5, unit: 'hours'),
      ]);
      expect(timer?.id, 2);
      expect(timer?.subtitle, isEmpty);
      expect(shortcutTimer(const [ShinyHunt(id: 1, form: 1)]), isNull);
    });

    testWidgets('o botão de parar: para no horário do toque', (tester) async {
      final session = DateTime.now().subtract(const Duration(hours: 1));
      final timed = await backend.saveShinyHunt(
        ShinyHunt(id: 0, form: 1, unit: 'hours', runningSince: session),
      );
      final stopped = await hunt(4, unit: 'hours');
      native.stops = [
        (hunt: timed.id, at: session.add(const Duration(minutes: 10))),
        (hunt: stopped.id, at: session),
        (hunt: 999, at: session),
      ];
      await pump(tester);
      await tester.pumpAndSettle();

      final saved = (await backend.fetchShinyHunts()).firstWhere(
        (h) => h.id == timed.id,
      );
      expect(saved.running, isFalse);
      expect(saved.accumulatedSeconds, 600);
      expect(native.published.last.timer, isNull);
    });

    test('parar antes do começo vale o começo; sem horário, agora', () async {
      final container = createContainer(
        overrides: [
          huntCooldownStorageProvider.overrideWithValue(
            InMemoryHuntCooldownStorage(),
          ),
          lastHuntStorageProvider.overrideWithValue(InMemoryLastHuntStorage()),
        ],
      );
      final actions = container.read(shinyHuntActionsProvider);
      final session = DateTime.now().subtract(const Duration(minutes: 5));
      final timed = await actions.save(
        ShinyHunt(id: 0, form: 1, unit: 'hours', runningSince: session),
      );
      final early = await actions.stopTimer(
        timed,
        at: session.subtract(const Duration(hours: 1)),
      );
      expect(early.accumulatedSeconds, 0);
      final now = await actions.stopTimer(
        await actions.save(early.copyWith(runningSince: session)),
      );
      expect(now.accumulatedSeconds, greaterThanOrEqualTo(300));
    });

    test('parada que não grava fica de fora', () async {
      final native = FakeNativeShortcuts()
        ..stops = [(hunt: 1, at: DateTime(2027))];
      final container = createContainer(
        overrides: [
          shinyHuntRepositoryProvider.overrideWithValue(_Refusing()),
          nativeShortcutsProvider.overrideWithValue(native),
          huntCooldownStorageProvider.overrideWithValue(
            InMemoryHuntCooldownStorage(),
          ),
          lastHuntStorageProvider.overrideWithValue(InMemoryLastHuntStorage()),
          shinyHuntsProvider.overrideWith(
            (ref) async => [
              ShinyHunt(
                id: 1,
                form: 1,
                unit: 'hours',
                runningSince: DateTime(2026),
              ),
            ],
          ),
        ],
      );
      expect(await container.read(shortcutsControllerProvider).drain(), isNull);
    });
  });

  group('o que abrir (#498)', () {
    testWidgets('Continuar caçada: o modo foco, que vira a última usada', (
      tester,
    ) async {
      final a = await hunt(1);
      final b = await hunt(4);
      await last.write(a.id);
      native.launch = OpenHuntFocus(b.id);
      await pump(tester, size: compactSize);
      expect(find.byType(HuntFocusPage), findsOne);
      expect(native.published.last.defaultHunt, b.id);
    });

    testWidgets('o toque na Live Activity: o foco da caçada por tempo (#496)', (
      tester,
    ) async {
      final timed = await backend.saveShinyHunt(
        ShinyHunt(id: 0, form: 1, unit: 'hours', runningSince: DateTime.now()),
      );
      native.launch = OpenHuntFocus(timed.id);
      await pump(tester, size: compactSize);
      expect(find.byType(HuntFocusPage), findsOne);
    });

    testWidgets('com o modo foco aberto, o widget não empilha outro', (
      tester,
    ) async {
      final a = await hunt(1);
      final b = await hunt(4);
      native.launch = OpenHuntFocus(b.id);
      await pump(tester, size: compactSize);
      // Os detalhes abertos por cima do modo foco.
      await tester.tap(find.byKey(const ValueKey('hunt-focus-details')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hunt-focus-details-sheet')), findsOne);

      // A mesma caçada: fecha o que está por cima e fica no mesmo.
      native
        ..launch = OpenHuntFocus(b.id)
        ..notify();
      await tester.pumpAndSettle();
      expect(find.byType(HuntFocusPage), findsOne);
      expect(
        find.byKey(const ValueKey('hunt-focus-details-sheet')),
        findsNothing,
      );

      // Outra caçada: ela toma o lugar.
      native
        ..launch = OpenHuntFocus(a.id)
        ..notify();
      await tester.pumpAndSettle();
      expect(
        tester.widget<HuntFocusPage>(find.byType(HuntFocusPage)).huntId,
        a.id,
      );

      // Fechar volta para a lista, sem outro modo foco embaixo.
      await tester.tap(find.byTooltip('Sair do modo foco'));
      await tester.pumpAndSettle();
      expect(find.byType(HuntFocusPage), findsNothing);
      native
        ..launch = OpenHuntFocus(a.id)
        ..notify();
      await tester.pumpAndSettle();
      expect(find.byType(HuntFocusPage), findsOne);
    });

    testWidgets('Encontrei!: o cadastro do espécime', (tester) async {
      final a = await hunt(1);
      native.launch = OpenHuntFound(a.id);
      await pump(tester);
      expect(find.byType(SpecimenFormPage), findsOne);
    });

    testWidgets('Caçadas, e caçada que não existe mais: a lista', (
      tester,
    ) async {
      native.launch = const OpenHuntFocus(999);
      await pump(tester);
      expect(find.byType(HuntFocusPage), findsNothing);
      expect(find.text('Ativas'), findsWidgets);

      native
        ..launch = const OpenHunts()
        ..notify();
      await tester.pumpAndSettle();
      expect(find.text('Ativas'), findsWidgets);
    });
  });

  group('Ajustes → Atalhos e Siri (#494)', () {
    testWidgets('fora do app do iPhone, o item não aparece', (tester) async {
      await pumpFullApp(tester, backend: backend);
      await openSettingsTab(tester);
      expect(find.text('Atalhos e Siri'), findsNothing);
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('a caçada do +1, a vibração e o app Atalhos '
          '(${size.width.toInt()}px)', (tester) async {
        final a = await hunt(1);
        final b = await hunt(4);
        await pump(tester, size: size);
        await openSettingsTab(tester);
        await tester.tap(find.text('Atalhos e Siri'));
        await tester.pumpAndSettle();
        expect(find.byType(ShortcutsSettingsPage), findsOne);
        String name(ShinyHunt h) =>
            native.published.last.hunts.firstWhere((s) => s.id == h.id).name;
        final aName = name(a);
        final bName = name(b);
        // Sem caçada usada, a primeira: a de atividade mais recente (#514).
        expect(find.text('Agora: $bName'), findsOne);

        await tester.tap(find.text(aName));
        await tester.pumpAndSettle();
        expect(await storage.read(), (fixedHunt: a.id, vibrate: true));
        expect(native.published.last.defaultHunt, a.id);

        await tester.tap(find.text('A última usada'));
        await tester.pumpAndSettle();
        expect(native.published.last.defaultHunt, b.id);

        await tester.tap(find.text('Vibrar a cada +1'));
        await tester.pumpAndSettle();
        expect(await storage.read(), (fixedHunt: null, vibrate: false));
        expect(native.published.last.vibrate, isFalse);

        await tester.scrollUntilVisible(
          find.text('Abrir o app Atalhos'),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Abrir o app Atalhos'));
        expect(links, ['shortcuts://']);
      });
    }

    testWidgets('em inglês, sem caçada; a escolha guardada vale', (
      tester,
    ) async {
      storage = InMemoryShortcutsStorage((fixedHunt: 77, vibrate: false));
      await pumpWidgetApp(
        tester,
        const ShortcutsSettingsPage(),
        locale: const Locale('en'),
        hunts: backend,
        overrides: [shortcutsStorageProvider.overrideWithValue(storage)],
      );
      await tester.pumpAndSettle();
      expect(find.text('Shortcuts and Siri'), findsOne);
      expect(find.text('No hunt in progress'), findsOne);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      expect(find.textContaining('Add one in iShinyDex'), findsOne);
    });
  });

  group('preferências que chegam depois', () {
    test('a escolha feita antes de a guardada chegar vale', () async {
      final container = createContainer(
        overrides: [
          shortcutsStorageProvider.overrideWithValue(
            InMemoryShortcutsStorage((fixedHunt: 3, vibrate: true)),
          ),
          lastHuntStorageProvider.overrideWithValue(InMemoryLastHuntStorage(8)),
        ],
      );
      expect(
        container.read(shortcutsSettingsProvider),
        defaultShortcutsSettings,
      );
      await container
          .read(shortcutsSettingsProvider.notifier)
          .setVibrate(on: false);
      expect(container.read(lastHuntProvider), isNull);
      container.read(lastHuntProvider.notifier)
        ..mark(2)
        ..mark(2);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(shortcutsSettingsProvider), (
        fixedHunt: null,
        vibrate: false,
      ));
      expect(container.read(lastHuntProvider), 2);
    });

    test('a guardada chega', () async {
      final container =
          createContainer(
              overrides: [
                shortcutsStorageProvider.overrideWithValue(
                  InMemoryShortcutsStorage((fixedHunt: 3, vibrate: true)),
                ),
                lastHuntStorageProvider.overrideWithValue(
                  InMemoryLastHuntStorage(8),
                ),
              ],
            )
            ..read(shortcutsSettingsProvider)
            ..read(lastHuntProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(shortcutsSettingsProvider), (
        fixedHunt: 3,
        vibrate: true,
      ));
      expect(container.read(lastHuntProvider), 8);
    });
  });
}
