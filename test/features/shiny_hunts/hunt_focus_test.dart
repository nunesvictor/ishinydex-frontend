import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/widgets/mark_icons.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/data/hunt_cooldown_storage.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_focus_page.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_lists.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

import '../../helpers/helpers.dart';

/// O aparelho que atende o pedido de tela acesa.
class _Wakelock extends WakelockPlusPlatformInterface
    with MockPlatformInterfaceMixin {
  bool on = false;

  @override
  Future<void> toggle({required bool enable}) async => on = enable;

  @override
  Future<bool> get enabled async => on;
}

const _methods = [
  ShinyMethod(
    id: 'random',
    label: 'Encontro aleatório',
    units: ['encounters', 'hours'],
    versions: {},
  ),
  ShinyMethod(id: 'sr', label: 'Soft reset', units: ['resets'], versions: {}),
  ShinyMethod(id: 'sos', label: 'SOS', units: ['encounters'], versions: {}),
  ShinyMethod(id: 'never', label: 'Nunca', units: ['encounters'], versions: {}),
];

final _rules = {
  'random': const OddsRule(
    method: 'random',
    versions: {},
    kind: OddsKind.chance,
    odds: 100,
  ),
  'sos': const OddsRule(
    method: 'sos',
    versions: {},
    kind: OddsKind.chance,
    odds: 100,
    steps: [ChainStep(0, odds: 100), ChainStep(10, odds: 50)],
  ),
  'never': const OddsRule(
    method: 'never',
    versions: {},
    kind: OddsKind.rolls,
    rolls: 0,
  ),
};

void main() {
  final start = DateTime(2026, 12, 23, 10);
  late DateTime now;
  late FakeBackend backend;
  late int saveId;
  final original = wakelockPlusPlatformInstance;

  setUp(() async {
    now = start;
    backend = FakeBackend.seeded();
    final ot = backend.addTrainer(
      name: 'Ash',
      trainerId: '1',
      version: 'scarlet',
    );
    saveId = (await backend.createSave(trainerId: ot)).id;
  });

  tearDown(() => wakelockPlusPlatformInstance = original);

  Future<ShinyHunt> add(ShinyHunt hunt) => backend.saveShinyHunt(hunt);

  Future<ShinyHunt> hunt(int id) async =>
      (await backend.fetchShinyHunts()).firstWhere((h) => h.id == id);

  Future<void> pump(
    WidgetTester tester, {
    Size size = compactSize,
    Locale locale = portuguese,
    HuntCooldownStorage? cooldown,
  }) => pumpWidgetApp(
    tester,
    const Scaffold(body: HuntCards(paused: false)),
    size: size,
    locale: locale,
    hunts: backend,
    cooldown: cooldown,
    overrides: [
      fakeBackendProvider.overrideWithValue(backend),
      clockProvider.overrideWithValue(() => now),
      shinyMethodsProvider.overrideWithValue(
        (_, {fromGo = false, formId}) => _methods,
      ),
      huntableInProvider.overrideWithValue((_, _) => true),
      oddsRuleProvider.overrideWithValue((method, _) => _rules[method]),
    ],
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Finder plusOne() => find.widgetWithText(FilledButton, '1');

  Future<void> close(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Sair do modo foco'));
    expect(find.byType(HuntFocusPage), findsNothing);
  }

  testWidgets('pelo menu: o cartão maior, o +1 e o ritmo da sessão', (
    tester,
  ) async {
    final h = await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
    );
    await pump(tester);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Mais ações'));
    await tap(tester, find.text('Modo foco'));

    expect(find.byType(HuntFocusPage), findsOne);
    // Sem o plugin, a tela não fica acesa: sem o selo.
    expect(find.byKey(const ValueKey('focus-screen-on')), findsNothing);
    // No modo foco, o menu não oferece o modo foco.
    await tap(tester, find.byTooltip('Mais ações'));
    expect(find.text('Modo foco'), findsNothing);
    expect(find.text('Encontrei!'), findsOne);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    expect(find.text('Ritmo: medindo…'), findsOne);
    expect(find.text('Aparece depois de alguns +1 nesta sessão.'), findsOne);
    // O +1 daqui grava na caçada, como o do cartão.
    await tap(tester, plusOne());
    expect((await hunt(h.id)).count, 11);
    for (var i = 0; i < 3; i++) {
      now = now.add(const Duration(seconds: 12));
      await tap(tester, plusOne());
    }
    expect((await hunt(h.id)).count, 14);
    // Três passos em 36 s: 300 por hora. O redesenho periódico pega o
    // tempo que passou.
    await tester.pump(const Duration(seconds: 15));
    expect(
      find.text('300 encontros/h nesta sessão', findRichText: true),
      findsOne,
    );
    // 1/100 com 14 encontros: 0,14×. Só a próxima marca, 1× (#469).
    expect(find.byKey(const ValueKey('hunt-pace-mark-2')), findsNothing);
    expect(
      find.text('até 1×: faltam 86 · 18 min', findRichText: true),
      findsOne,
    );

    // Seis minutos fora do app: a sessão acaba, e o ritmo volta a medir
    // (#479).
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    now = now.add(const Duration(minutes: 6));
    [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
    expect(find.text('Ritmo: medindo…'), findsOne);

    await close(tester);
    expect(find.byKey(ValueKey('hunt-card-${h.id}')), findsOne);
  });

  testWidgets('tocar no nome abre; tela acesa com o selo, devolvida ao sair', (
    tester,
  ) async {
    final wakelock = _Wakelock();
    wakelockPlusPlatformInstance = wakelock;
    await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
    );
    await pump(tester, size: expandedSize);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));

    expect(find.byType(HuntFocusPage), findsOne);
    expect(find.text('Tela acesa'), findsOne);
    expect(wakelock.on, isTrue);
    // O cartão do modo foco não abre outro modo foco.
    expect(
      find.descendant(
        of: find.byType(HuntFocusPage),
        matching: find.byKey(const ValueKey('hunt-open-focus')),
      ),
      findsNothing,
    );
    // O app vai para o fundo: o navegador solta a tela acesa. Na volta, a
    // tela de foco pede de novo (#467).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    wakelock.on = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(wakelock.on, isTrue);
    expect(find.text('Tela acesa'), findsOne);
    await close(tester);
    expect(wakelock.on, isFalse);
  });

  testWidgets('pausar pelo menu fecha o modo foco', (tester) async {
    final h = await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
    );
    await pump(tester);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));
    await tap(tester, find.byTooltip('Mais ações'));
    await tap(tester, find.text('Pausar'));

    expect((await hunt(h.id)).paused, isTrue);
    expect(find.byType(HuntFocusPage), findsNothing);
  });

  testWidgets('cronômetro: sem ritmo; sem regra: só o ritmo; sem chance: —', (
    tester,
  ) async {
    await add(const ShinyHunt(id: 0, form: 1, unit: 'hours'));
    final sr = await add(
      ShinyHunt(id: 0, form: 2, save: saveId, method: 'sr', unit: 'resets'),
    );
    final never = await add(
      ShinyHunt(id: 0, form: 3, save: saveId, method: 'never'),
    );
    await pump(tester, locale: english);
    await tester.pumpAndSettle();

    Future<void> open(int index) async {
      await tap(
        tester,
        find.byKey(const ValueKey('hunt-open-focus')).at(index),
      );
      expect(find.byType(HuntFocusPage), findsOne);
    }

    // A ordem da lista: a do cronômetro primeiro.
    final ids = [
      for (final e in tester.widgetList<Card>(find.byType(Card)))
        (e.key! as ValueKey<String>).value,
    ];
    await open(
      ids.indexOf('hunt-card-${(await backend.fetchShinyHunts()).first.id}'),
    );
    expect(find.byKey(const ValueKey('hunt-pace-measuring')), findsNothing);
    expect(find.byKey(const ValueKey('hunt-pace')), findsNothing);
    await tap(tester, find.byTooltip('Leave focus mode'));

    Future<void> paced(int huntId) async {
      await open(ids.indexOf('hunt-card-$huntId'));
      expect(find.text('Pace: measuring…'), findsOne);
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(seconds: 10));
        await tap(tester, plusOne());
      }
    }

    await paced(sr.id);
    expect(
      find.text('360 resets/h this session', findRichText: true),
      findsOne,
    );
    expect(find.byKey(const ValueKey('hunt-pace-mark-1')), findsNothing);
    await tap(tester, find.byTooltip('Leave focus mode'));

    await paced(never.id);
    expect(find.text('until 1×: —', findRichText: true), findsOne);
    expect(find.text('until 2×: —', findRichText: true), findsNothing);
    await tap(tester, find.byTooltip('Leave focus mode'));
  });

  testWidgets('número grande com o sinal do toque, tique e −1 (#467)', (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final h = await add(
      ShinyHunt(
        id: 0,
        form: 1,
        save: saveId,
        method: 'sos',
        count: 1233,
        chain: 12,
        bestChain: 12,
      ),
    );
    await pump(tester);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));

    // O número sozinho no centro; a unidade e a cadeia embaixo.
    expect(find.text('1.233'), findsOne);
    expect(find.text('encontros · cadeia 12'), findsOne);
    // A cadeia fica no número: o painel não repete a linha dela.
    expect(find.text('Cadeia atual '), findsNothing);
    expect(find.text('Quebrou'), findsOne);
    expect(find.byKey(const ValueKey('hunt-count-ghost')), findsNothing);

    await tester.tap(plusOne());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('1.234'), findsOne);
    expect(find.text('+1'), findsOne);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await tester.pumpAndSettle();
    expect((await hunt(h.id)).count, 1234);

    await tap(tester, find.byTooltip('Menos um (segure para repetir)'));
    expect(find.text('1.233'), findsOne);
    expect(find.text('−1'), findsOne);
    expect(haptics, hasLength(2));

    // Tocar no número abre a digitação, como no cartão.
    final count = find.byKey(const ValueKey('hunt-count'));
    await tap(tester, count);
    // Sem a unidade no fim do campo: ela já está embaixo, e no tamanho do
    // número escondia os botões (#490).
    expect(tester.widget<TextField>(count).decoration?.suffixText, isNull);
    expect(find.byTooltip('Menos um (segure para repetir)'), findsOne);
    await tester.enterText(count, '2000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await hunt(h.id)).count, 2000);
    expect(find.text('2.000'), findsOne);

    // O ✓ da barra do teclado do iPhone só fecha o teclado: a edição
    // termina quando a tela volta ao tamanho (#492).
    await tap(tester, count);
    await tester.enterText(count, '2100');
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(tester.widget<TextField>(count).focusNode?.hasFocus, isTrue);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(count).focusNode?.hasFocus, isFalse);
    expect((await hunt(h.id)).count, 2100);
    // O Quebrou da linha das odds zera a cadeia.
    await tap(tester, find.text('Quebrou'));
    expect((await hunt(h.id)).chain, 0);
    await close(tester);
  });

  testWidgets('cronômetro no modo foco: tempo grande e Iniciar/Parar', (
    tester,
  ) async {
    final h = await add(
      const ShinyHunt(id: 0, form: 1, unit: 'hours', accumulatedSeconds: 3600),
    );
    await pump(tester);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));

    expect(find.text('1 h 00 min'), findsOne);
    // Parado, tocar no tempo corrige o acumulado.
    await tap(tester, find.byKey(const ValueKey('hunt-time')));
    expect(find.byType(AlertDialog), findsOne);
    await tap(tester, find.text('Cancelar'));

    await tap(tester, find.text('Iniciar'));
    expect((await hunt(h.id)).running, isTrue);
    expect(find.byKey(const ValueKey('hunt-recording')), findsOne);
    await tap(tester, find.text('Parar'));
    expect((await hunt(h.id)).running, isFalse);
    await close(tester);
  });

  testWidgets('na unidade cadeia, o número são os encontros (#469)', (
    tester,
  ) async {
    await add(
      ShinyHunt(
        id: 0,
        form: 1,
        save: saveId,
        method: 'sos',
        unit: 'chains',
        count: 310,
        chain: 261,
        bestChain: 261,
      ),
    );
    await pump(tester);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));
    expect(find.text('310'), findsOne);
    expect(find.text('encontros · cadeia 261'), findsOne);
    // O ritmo também é de encontros.
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(seconds: 12));
      await tap(tester, plusOne());
    }
    await tester.pump(const Duration(seconds: 15));
    expect(
      find.textContaining('300 encontros/h', findRichText: true),
      findsOne,
    );
    await close(tester);
  });

  group('v4 (#478)', () {
    Finder sheet() => find.byKey(const ValueKey('hunt-focus-details-sheet'));

    Future<void> closeSheet(WidgetTester tester) async {
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(sheet(), findsNothing);
    }

    testWidgets('o sprite alterna; o nome abre os detalhes, com o Quebrou', (
      tester,
    ) async {
      final h = await add(
        ShinyHunt(
          id: 0,
          form: 1,
          save: saveId,
          method: 'sos',
          count: 1233,
          chain: 12,
          bestChain: 12,
        ),
      );
      await pump(tester);
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));
      // A linha das odds: a cadeia e o múltiplo, sem a barra.
      expect(find.textContaining('cadeia 12 · 24,9×'), findsOne);
      expect(find.byKey(const ValueKey('hunt-odds-progress')), findsNothing);

      expect(find.text('Shiny'), findsOne);
      await tap(tester, find.byKey(const ValueKey('focus-sprite')));
      expect(find.text('Normal'), findsOne);
      expect(find.byTooltip('Mostrar o shiny'), findsOne);
      await tap(tester, find.byKey(const ValueKey('focus-sprite')));
      expect(find.text('Shiny'), findsOne);

      // Sem objetivo, o ⓘ vai na linha do nome (#486).
      expect(find.byKey(const ValueKey('hunt-goal')), findsNothing);
      expect(
        tester.getCenter(find.byKey(const ValueKey('hunt-focus-info'))).dy,
        closeTo(
          tester
              .getCenter(
                find.descendant(
                  of: find.byKey(const ValueKey('hunt-focus-details')),
                  matching: find.byType(ShinyIcon),
                ),
              )
              .dy,
          1,
        ),
      );
      await tap(tester, find.byKey(const ValueKey('hunt-focus-details')));
      expect(sheet(), findsOne);
      // As odds completas: a linha da cadeia e a barra.
      expect(
        find.descendant(of: sheet(), matching: find.text('Cadeia atual ')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: sheet(),
          matching: find.byKey(const ValueKey('hunt-odds-progress')),
        ),
        findsOne,
      );
      await tap(
        tester,
        find.descendant(of: sheet(), matching: find.text('Quebrou')),
      );
      expect((await hunt(h.id)).chain, 0);
      // Sem cadeia, o Quebrou dos detalhes desliga.
      expect(
        tester
            .widget<OutlinedButton>(
              find.descendant(
                of: sheet(),
                matching: find.widgetWithText(OutlinedButton, 'Quebrou'),
              ),
            )
            .onPressed,
        isNull,
      );
      await closeSheet(tester);
      await close(tester);
    });

    testWidgets('caçada de uma pré-evolução: o objetivo sob o nome', (
      tester,
    ) async {
      await add(
        ShinyHunt(id: 0, form: 4, goal: 6, save: saveId, method: 'random'),
      );
      await pump(tester);
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));
      expect(find.byKey(const ValueKey('hunt-goal')), findsOne);
      // Com o objetivo, o ⓘ fecha a linha dele (#486).
      expect(
        tester.getCenter(find.byKey(const ValueKey('hunt-focus-info'))).dy,
        tester.getCenter(find.byKey(const ValueKey('hunt-goal'))).dy,
      );
      // Sem encontros, a linha das odds não tem múltiplo.
      expect(find.textContaining('×'), findsNothing);
      await close(tester);
    });

    testWidgets('o menu: detalhes, intervalo no +1, editar e Encontrei!', (
      tester,
    ) async {
      final storage = InMemoryHuntCooldownStorage();
      final h = await add(
        ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
      );
      await pump(tester, cooldown: storage);
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));

      await tap(tester, find.byTooltip('Mais ações'));
      await tap(tester, find.text('Detalhes da caçada'));
      expect(sheet(), findsOne);
      await closeSheet(tester);

      // Desligado, dois toques seguidos contam os dois.
      await tester.tap(plusOne());
      await tester.pumpAndSettle();
      await tester.tap(plusOne());
      await tester.pumpAndSettle();
      expect((await hunt(h.id)).count, 12);

      await tap(tester, find.byTooltip('Mais ações'));
      // Uma linha no item; o aviso dos dois aparelhos fica na dica (#483).
      expect(find.text('Trava o +1 por 0,5 s'), findsOne);
      expect(
        find.byTooltip(
          'Bloqueia o +1 por 0,5 s depois de cada toque. '
          'Desligue ao caçar em dois aparelhos.',
        ),
        findsOne,
      );
      expect(find.byIcon(Icons.timer_outlined), findsOne);
      // O menu destoa do quadro do sprite no tema escuro.
      final menu = tester.widget<Material>(
        find
            .ancestor(
              of: find.text('Trava o +1 por 0,5 s'),
              matching: find.byType(Material),
            )
            .last,
      );
      expect(
        menu.color,
        Theme.of(tester.element(find.text('Trava o +1 por 0,5 s')))
            .colorScheme
            .surfaceContainerHighest,
      );
      // A chave só mostra: quem troca é o item do menu.
      tester
          .widget<Switch>(find.byKey(const ValueKey('hunt-cooldown-switch')))
          .onChanged!(true);
      expect(await storage.read(), isFalse);
      await tap(tester, find.text('Intervalo no +1'));
      expect(await storage.read(), isTrue);

      // Ligado: o segundo toque cai no intervalo; o −1 segue livre.
      await tester.tap(plusOne());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('hunt-cooldown')), findsOne);
      await tester.tap(plusOne(), warnIfMissed: false);
      await tester.pump();
      await tester.tap(find.byTooltip('Menos um (segure para repetir)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hunt-cooldown')), findsNothing);
      expect((await hunt(h.id)).count, 12);
      await tester.tap(plusOne());
      await tester.pumpAndSettle();
      expect((await hunt(h.id)).count, 13);

      await tap(tester, find.byTooltip('Mais ações'));
      await tap(tester, find.text('Editar'));
      expect(find.text('Editar caçada'), findsOne);
      Navigator.of(tester.element(find.text('Editar caçada'))).pop();
      await tester.pumpAndSettle();

      await tap(tester, find.byTooltip('Mais ações'));
      await tap(tester, find.text('Encontrei!'));
      // O cadastro do espécime abre por cima do modo foco.
      expect(find.byType(HuntFocusPage, skipOffstage: false), findsOne);
      expect(find.byKey(const ValueKey('hunt-focus-details')), findsNothing);
    });

    testWidgets('em pé numa tela baixa: o sprite menor', (tester) async {
      await add(
        ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
      );
      await pump(tester, size: const Size(360, 600));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('hunt-open-focus')));
      expect(
        tester.getSize(find.byKey(const ValueKey('focus-sprite'))).width,
        96,
      );
      await close(tester);
    });
  });
}
