import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/domain/hunt_log.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_hunt_repository.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/active_hunt_tile.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_lists.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';

final _now = DateTime(2026, 10, 9, 12);

const _methods = [
  ShinyMethod(id: 'sr', label: 'Soft reset', units: ['resets'], versions: {}),
  ShinyMethod(
    id: 'random',
    label: 'Encontro aleatório',
    units: ['encounters', 'hours'],
    versions: {},
  ),
];

/// Falha a primeira leitura e as gravações.
class _Failing implements ShinyHuntRepository {
  bool failRead = true;

  @override
  Future<List<ShinyHunt>> fetchShinyHunts() async {
    if (failRead) {
      failRead = false;
      throw const NotFoundFailure();
    }
    return const [];
  }

  @override
  Future<ShinyHunt> saveShinyHunt(ShinyHunt hunt, {DateTime? at}) async =>
      throw const DataFailure(Problem.invalidData());

  @override
  List<HuntEvent> huntEvents(int huntId) => const [];

  @override
  Future<void> deleteShinyHunt(int huntId) async =>
      throw const DataFailure(Problem.invalidData());
}

void main() {
  late FakeBackend backend;
  late int saveId;

  setUp(() async {
    backend = FakeBackend.seeded();
    final ot = backend.addTrainer(
      name: 'Ash',
      trainerId: '1',
      version: 'scarlet',
    );
    saveId = (await backend.createSave(trainerId: ot)).id;
    final sword = backend.addTrainer(
      name: 'Ash',
      trainerId: '2',
      version: 'sword',
    );
    await backend.createSave(trainerId: sword);
    final frlg = backend.addTrainer(
      name: 'Ash',
      trainerId: '3',
      version: 'firered',
    );
    await backend.createSave(trainerId: frlg);
  });

  Future<ShinyHunt> add(ShinyHunt hunt) => backend.saveShinyHunt(hunt);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    ShinyHuntRepository? hunts,
    Locale locale = portuguese,
    Size size = const Size(420, 2400),
  }) => pumpWidgetApp(
    tester,
    child,
    locale: locale,
    size: size,
    hunts: hunts ?? backend,
    overrides: [
      // A folha do card (#243) abre depois do "Encontrei!": sem a captura
      // de verdade, que trava sem `runAsync`.
      pngCapturerProvider.overrideWithValue(
        (_, _) async => Uint8List.fromList([1]),
      ),
      fakeBackendProvider.overrideWithValue(backend),
      clockProvider.overrideWithValue(() => _now),
      shinyMethodsProvider.overrideWithValue(
        (_, {fromGo = false, formId}) => _methods,
      ),
      // Nenhuma forma pode ser caçada em Sword.
      huntableInProvider.overrideWithValue((_, version) => version != 'sword'),
    ],
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Finder inCard(int id, Finder finder) => find.descendant(
    of: find.byKey(ValueKey('hunt-card-$id')),
    matching: finder,
  );

  /// Digita a contagem no próprio número do cartão (#281) e confirma.
  Future<void> typeCount(WidgetTester tester, int id, String text) async {
    final field = inCard(id, find.byKey(const ValueKey('hunt-count')));
    await tap(tester, field);
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<ShinyHunt> hunt(int id) async =>
      (await backend.fetchShinyHunts()).firstWhere((h) => h.id == id);

  testWidgets('em andamento: contador, cronômetro, bloqueio e menu', (
    tester,
  ) async {
    final counter = await add(
      ShinyHunt(
        id: 0,
        form: 1,
        save: saveId,
        method: 'random',
        count: 10,
        startedAt: DateTime(2026, 9),
      ),
    );
    final running = await add(
      ShinyHunt(
        id: 0,
        form: 2,
        unit: 'hours',
        runningSince: _now.subtract(const Duration(hours: 1)),
      ),
    );
    final timed = await add(const ShinyHunt(id: 0, form: 3, unit: 'hours'));
    await pump(tester, const Scaffold(body: HuntCards(paused: false)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('hunt-running-banner')), findsOne);
    expect(find.text('Scarlet · Encontro aleatório'), findsOne);
    expect(find.textContaining('sem data de início'), findsWidgets);
    // Bloqueado pelo cronômetro do Ivysaur.
    final plus = inCard(counter.id, find.widgetWithText(FilledButton, '1'));
    expect(tester.widget<FilledButton>(plus).onPressed, isNull);
    expect(find.text('1 h 00 min'), findsOne);
    await tester.pump(const Duration(seconds: 30));

    await tap(tester, inCard(running.id, find.text('Parar')));
    expect((await hunt(running.id)).running, isFalse);
    expect(find.byKey(const ValueKey('hunt-running-banner')), findsNothing);

    await tap(tester, plus);
    expect((await hunt(counter.id)).count, 11);
    await tap(
      tester,
      inCard(counter.id, find.byTooltip('Menos um (segure para repetir)')),
    );
    expect((await hunt(counter.id)).count, 10);
    // A contagem editada no lugar (#281): tocar seleciona o número cru.
    final count = inCard(counter.id, find.byKey(const ValueKey('hunt-count')));
    expect(inCard(counter.id, find.text('10 encontros')), findsOne);
    await tap(tester, count);
    final editing = tester.widget<TextField>(count).controller!.value;
    expect(editing.text, '10');
    expect(
      editing.selection,
      const TextSelection(baseOffset: 0, extentOffset: 2),
    );
    expect(find.text('encontros'), findsOne);
    // Enter (ou o "OK" do iPhone) grava.
    await tester.enterText(count, '25');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await hunt(counter.id)).count, 25);
    expect(inCard(counter.id, find.text('25 encontros')), findsOne);
    // Esc cancela.
    await tap(tester, count);
    await tester.enterText(count, '99');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect((await hunt(counter.id)).count, 25);
    expect(inCard(counter.id, find.text('25 encontros')), findsOne);
    // Vazio volta ao anterior.
    await tap(tester, count);
    await tester.enterText(count, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await hunt(counter.id)).count, 25);
    // Tocar fora grava.
    await tap(tester, count);
    await tester.enterText(count, '30');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect((await hunt(counter.id)).count, 30);
    // O +1 com o campo aberto grava o digitado e soma em cima.
    await tap(tester, count);
    await tester.enterText(count, '40');
    await tap(tester, plus);
    expect((await hunt(counter.id)).count, 41);
    await typeCount(tester, counter.id, '25');
    expect((await hunt(counter.id)).count, 25);

    // Segurar +1 repete e acelera; grava uma vez só, ao soltar (#209).
    var gesture = await tester.startGesture(tester.getCenter(plus));
    await tester.pump(kLongPressTimeout);
    await tester.pump(const Duration(milliseconds: 1250));
    expect(inCard(counter.id, find.text('29 encontros')), findsOne);
    expect((await hunt(counter.id)).count, 25);
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await hunt(counter.id)).count, 29);
    // Segurar −1 para no 0.
    await typeCount(tester, counter.id, '1');
    gesture = await tester.startGesture(
      tester.getCenter(inCard(counter.id, find.byIcon(Icons.remove))),
    );
    await tester.pump(kLongPressTimeout);
    await tester.pump(const Duration(milliseconds: 1250));
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await hunt(counter.id)).count, 0);

    // Tocar no tempo parado corrige o acumulado (#205).
    await tap(
      tester,
      inCard(timed.id, find.byKey(const ValueKey('hunt-time'))),
    );
    await tap(tester, find.text('Cancelar'));
    expect((await hunt(timed.id)).accumulatedSeconds, 0);
    await tap(
      tester,
      inCard(timed.id, find.byKey(const ValueKey('hunt-time'))),
    );
    // As horas abrem selecionadas, e o Enter confirma (#281).
    final hours = find.byKey(const ValueKey('hunt-hours-input'));
    expect(
      tester.widget<TextField>(hours).controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 1),
    );
    await tester.enterText(
      find.byKey(const ValueKey('hunt-minutes-input')),
      '15',
    );
    await tester.enterText(hours, '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await hunt(timed.id)).accumulatedSeconds, 8100);
    expect(find.text('2 h 15 min'), findsOne);
    // O Enter nos minutos também confirma.
    await tap(
      tester,
      inCard(timed.id, find.byKey(const ValueKey('hunt-time'))),
    );
    await tester.enterText(
      find.byKey(const ValueKey('hunt-minutes-input')),
      '30',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await hunt(timed.id)).accumulatedSeconds, 9000);

    await tap(tester, inCard(timed.id, find.text('Iniciar')));
    // Rodando, o tempo não abre o diálogo.
    await tap(
      tester,
      inCard(timed.id, find.byKey(const ValueKey('hunt-time'))),
    );
    expect(find.text('Tempo da caçada'), findsNothing);
    expect((await hunt(timed.id)).running, isTrue);

    // Menu: Editar abre a folha; Pausar leva a Pausadas.
    await tap(tester, inCard(counter.id, find.byTooltip('Mais ações')));
    await tap(tester, find.text('Editar'));
    expect(find.text('Editar caçada'), findsOne);
    await tap(tester, find.text('Salvar'));
    await tap(tester, inCard(counter.id, find.byTooltip('Mais ações')));
    await tap(tester, find.text('Pausar'));
    expect((await hunt(counter.id)).paused, isTrue);

    // Encontrei!: o cadastro preenchido; salvar apaga a caçada.
    await tap(tester, inCard(timed.id, find.byTooltip('Mais ações')));
    await tap(tester, find.text('Encontrei!'));
    expect(find.text('Registro da caçada'), findsOne);
    await tap(tester, find.text('Salvar'));
    // A folha do card (#243): "Agora não" fecha.
    expect(find.text('Shiny registrado!'), findsOne);
    await tap(tester, find.text('Agora não'));
    expect(
      (await backend.fetchShinyHunts()).map((h) => h.id),
      unorderedEquals([counter.id, running.id]),
    );
  });

  testWidgets('lado a lado: as ações na mesma altura (#397)', (tester) async {
    // O primeiro tem o jogo, o método e o painel das odds; o segundo, não.
    final full = await add(
      ShinyHunt(
        id: 0,
        form: 1,
        save: saveId,
        method: 'random',
        count: 10,
        startedAt: DateTime(2026, 9),
      ),
    );
    final bare = await add(const ShinyHunt(id: 0, form: 2));
    await pump(
      tester,
      const Scaffold(body: HuntCards(paused: false)),
      size: expandedSize,
    );
    await tester.pumpAndSettle();

    Rect plus(int id) =>
        tester.getRect(inCard(id, find.widgetWithText(FilledButton, '1')));
    Rect card(int id) => tester.getRect(find.byKey(ValueKey('hunt-card-$id')));
    expect(card(full.id).top, card(bare.id).top);
    expect(card(full.id).left, lessThan(card(bare.id).left));
    expect(plus(full.id).bottom, plus(bare.id).bottom);
  });

  testWidgets('linha da caçada em andamento: jogo, método e contagem', (
    tester,
  ) async {
    await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 10),
    );
    await pump(tester, const Scaffold(body: ActiveHuntTile(formId: 1)));
    await tester.pumpAndSettle();
    expect(find.text('Caçada em andamento'), findsOne);
    expect(find.text('Scarlet · Encontro aleatório · 10 encontros'), findsOne);
  });

  testWidgets('em inglês: cartão, menu, pausadas e vazias', (tester) async {
    final hunt = await add(
      ShinyHunt(id: 0, form: 1, save: saveId, method: 'random', count: 1204),
    );
    await pump(
      tester,
      const Scaffold(body: HuntCards(paused: false)),
      locale: english,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('no start date'), findsOne);
    expect(inCard(hunt.id, find.text('1,204 encounters')), findsOne);
    await tap(tester, inCard(hunt.id, find.byTooltip('More actions')));
    expect(find.text('Found it!'), findsOne);
    expect(find.text('Pause'), findsOne);
    await tap(tester, find.text('Pause'));

    await pump(
      tester,
      const Scaffold(body: HuntCards(paused: true)),
      locale: english,
    );
    await tester.pumpAndSettle();
    expect(find.text('Paused hunts. The count is kept.'), findsOne);
    expect(find.text('Resume'), findsOne);
    await tap(tester, find.text('Delete'));
    expect(find.text('Delete the hunt?'), findsOne);
    await tap(tester, find.text('Delete').last);
    expect(find.textContaining('No paused hunts'), findsOne);
  });

  testWidgets('pausadas: retomar e excluir com confirmação', (tester) async {
    final paused = await add(
      ShinyHunt(
        id: 0,
        form: 1,
        paused: true,
        count: 5,
        unit: 'resets',
        pausedAt: DateTime(2026, 9, 20),
        startedAt: DateTime(2026, 9),
      ),
    );
    final other = await add(
      ShinyHunt(id: 0, form: 2, paused: true, pausedAt: DateTime(2026, 9, 2)),
    );
    await pump(tester, const Scaffold(body: HuntCards(paused: true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('pausada em'), findsNWidgets(2));
    expect(find.text('5 resets'), findsOne);

    await tap(tester, inCard(paused.id, find.text('Excluir')));
    await tap(tester, find.text('Cancelar'));
    expect(await backend.fetchShinyHunts(), hasLength(2));
    await tap(tester, inCard(paused.id, find.text('Excluir')));
    await tap(tester, find.widgetWithText(FilledButton, 'Excluir'));
    expect(await backend.fetchShinyHunts(), hasLength(1));

    await tap(tester, inCard(other.id, find.text('Retomar')));
    expect((await hunt(other.id)).paused, isFalse);
    expect(find.textContaining('Nenhuma caçada pausada'), findsOne);
  });

  testWidgets('vazia, erro com retry e falha ao gravar', (tester) async {
    final failing = _Failing();
    await pump(
      tester,
      const Scaffold(body: HuntCards(paused: false)),
      hunts: failing,
    );
    await tester.pumpAndSettle();
    expect(find.text('Não encontrado.'), findsOne);
    await tap(tester, find.text('Tentar novamente'));
    expect(find.textContaining('Nenhuma caçada em andamento'), findsOne);
  });

  testWidgets('começar: escolhe forma, jogo, método, unidade e início', (
    tester,
  ) async {
    await pump(tester, const Scaffold(floatingActionButton: StartHuntButton()));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Começar caçada'));
    await tester.enterText(find.byType(TextField).last, 'ivysaur');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('form-2')));
    expect(find.text('Começar caçada'), findsWidgets);

    await tap(tester, find.byKey(const ValueKey('field-hunt-save')));
    // Só os saves de jogos onde a forma pode ser caçada.
    expect(find.textContaining('Sword'), findsNothing);
    // O save só de ida entra, com a etiqueta.
    expect(find.text('FireRed · Ash (3) · só ida'), findsWidgets);
    await tap(tester, find.textContaining('Scarlet').last);
    // Encontro aleatório aceita a unidade padrão (encontros): ela fica.
    await tap(tester, find.byKey(const ValueKey('field-hunt-method')));
    await tap(tester, find.text('Encontro aleatório').last);
    await tap(tester, find.byKey(const ValueKey('field-hunt-method')));
    await tap(tester, find.text('Soft reset').last);
    expect(find.text('resets'), findsOne);
    await tap(tester, find.byKey(const ValueKey('field-hunt-method')));
    await tap(tester, find.text('Encontro aleatório').last);
    await tap(tester, find.text('horas'));
    await tap(tester, find.byTooltip('Limpar o início'));
    expect(find.text('Opcional; dá para preencher depois'), findsOne);
    await tap(tester, find.text('Início'));
    await tap(tester, find.text('Cancelar'));
    await tap(tester, find.text('Início'));
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('Começar'));
    final created = (await backend.fetchShinyHunts()).single;
    expect(created.form, 2);
    expect(created.save, saveId);
    expect(created.method, 'random');
    expect(created.unit, 'hours');
    expect(created.startedAt, DateTime(2026, 10, 9));

    // Com um cronômetro rodando, não começa outra: o botão some.
    await backend.saveShinyHunt(created.copyWith(runningSince: _now));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, const Scaffold(floatingActionButton: StartHuntButton()));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('editar: trocar o início confirma; falha ao gravar', (
    tester,
  ) async {
    await add(
      ShinyHunt(id: 0, form: 1, startedAt: DateTime(2026, 9), count: 3),
    );
    await pump(tester, const Scaffold(body: HuntCards(paused: false)));
    await tester.pumpAndSettle();
    Future<void> editStart() async {
      await tap(tester, find.byTooltip('Mais ações'));
      await tap(tester, find.text('Editar'));
      await tap(tester, find.text('Início'));
      await tap(
        tester,
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('2'),
        ),
      );
      await tap(tester, find.text('OK'));
      await tap(tester, find.text('Salvar'));
    }

    await editStart();
    expect(find.text('Trocar a data de início?'), findsOne);
    await tap(tester, find.text('Cancelar'));
    expect(find.text('Editar caçada'), findsOne);
    await tap(tester, find.text('Salvar'));
    await tap(tester, find.text('Trocar'));
    expect((await backend.fetchShinyHunts()).single.startedAt?.day, 2);

    // Gravação recusada: a mensagem fica na folha.
    final failing = _Failing()..failRead = false;
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => startHuntFromPicker(context),
            child: const Text('abrir'),
          ),
        ),
      ),
      hunts: failing,
    );
    await tap(tester, find.text('abrir'));
    await tester.enterText(find.byType(TextField).last, 'ivysaur');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('form-2')));
    await tap(tester, find.text('Começar'));
    expect(find.text('Dados inválidos.'), findsOne);
  });

  testWidgets('falha numa ação do cartão vira mensagem', (tester) async {
    await add(const ShinyHunt(id: 0, form: 1));
    final failing = _FailingSaves(backend);
    await pump(
      tester,
      const Scaffold(body: HuntCards(paused: false)),
      hunts: failing,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(FilledButton, '1'));
    expect(find.text('Dados inválidos.'), findsOne);
  });
}

/// Lê do [backend], mas recusa gravar.
class _FailingSaves implements ShinyHuntRepository {
  _FailingSaves(this.backend);

  final FakeBackend backend;

  @override
  Future<List<ShinyHunt>> fetchShinyHunts() => backend.fetchShinyHunts();

  @override
  Future<ShinyHunt> saveShinyHunt(ShinyHunt hunt, {DateTime? at}) async =>
      throw const DataFailure(Problem.invalidData());

  @override
  List<HuntEvent> huntEvents(int huntId) => backend.huntEvents(huntId);

  @override
  Future<void> deleteShinyHunt(int huntId) => backend.deleteShinyHunt(huntId);
}
