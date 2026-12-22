import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/utils/origin_mark.dart';
import 'package:ishinydex/core/widgets/gender_icon.dart';
import 'package:ishinydex/core/widgets/mark_icons.dart';
import 'package:ishinydex/core/widgets/origin_mark_chip.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_hunt_repository.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_form_page.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/choice_select.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../fixtures/api_fixtures.dart';
import '../../helpers/helpers.dart';
import '../../helpers/mocks.dart';

final _form = FormRef.fromJson(
  registeredSlotJson['form'] as Map<String, dynamic>,
);

const _lockedText =
    'Esta forma é shiny locked: não existe shiny dela. '
    'Se não for o caso, desative o lock em Ajustes → Shiny locks.';

void main() {
  late MockSpecimenRepository repository;

  setUpAll(() => registerFallbackValue(const SpecimenDraft(form: 0)));

  setUp(() {
    repository = MockSpecimenRepository();
    when(() => repository.fetchForm(1))
        .thenAnswer((_) async => FormDetail.fromJson(formDetailJson));
    when(repository.fetchOptions)
        .thenAnswer((_) async => SpecimenOptions.fromJson(optionsJson));
    when(repository.fetchTrainers).thenAnswer(
      (_) async => const [Trainer(id: 12, name: 'Ash', trainerId: '123456')],
    );
  });

  Future<List<Specimen?>> pumpForm(
    WidgetTester tester, {
    int? specimenId,
    Size size = const Size(600, 1600),
    TargetPlatform platform = TargetPlatform.android,
    List<Override> overrides = const [],
    ShinyHuntRepository? hunts,
    Locale locale = portuguese,
  }) async {
    final results = <Specimen?>[];
    await pumpWidgetApp(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(
            await Navigator.of(context).push<Specimen>(
              MaterialPageRoute(
                builder: (_) => SpecimenFormPage(
                  form: _form,
                  specimenId: specimenId,
                  initialShiny: true,
                ),
              ),
            ),
          ),
          child: const Text('abrir'),
        ),
      ),
      size: size,
      platform: platform,
      locale: locale,
      hunts: hunts,
      overrides: [
        specimenRepositoryProvider.overrideWithValue(repository),
        ...overrides,
      ],
    );
    await tester.tap(find.text('abrir'));
    await tester.pump();
    return results;
  }

  Future<void> choose(WidgetTester tester, String field, String label) async {
    await tester.tap(find.byKey(ValueKey('field-$field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('marca de origem pelo OT: GO, GO Park, jogo e sem jogo (#360)', (
    tester,
  ) async {
    when(repository.fetchTrainers).thenAnswer(
      (_) async => const [
        Trainer(id: 12, name: 'Ash', trainerId: '123456'),
        Trainer(id: 20, name: 'Go', trainerId: '1', version: goVersion),
        Trainer(
          id: 21,
          name: 'Lgp',
          trainerId: '2',
          version: 'lets-go-pikachu',
        ),
        Trainer(id: 22, name: 'Sc', trainerId: '3', version: 'scarlet'),
      ],
    );
    when(() => repository.create(any()))
        .thenAnswer((invocation) async => const Specimen(id: 1, form: 1));
    await pumpForm(tester, size: const Size(400, 2400));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('field-mark-choice'));
    final goPark = find.text('Veio do GO pelo GO Park');
    // Sem OT: escolher a marca.
    expect(field, findsOneWidget);

    await choose(tester, 'ot', 'Go (1) · Pokémon GO');
    expect(find.text('Marca de origem: GO, do jogo do OT'), findsOneWidget);
    expect(field, findsNothing);
    expect(goPark, findsNothing);

    await choose(tester, 'ot', "Lgp (2) · Let's Go Pikachu");
    expect(find.text('Marca de origem: LGPE, do jogo do OT'), findsOneWidget);
    await tester.tap(goPark);
    await tester.pumpAndSettle();
    expect(find.text('Marca de origem: GO (GO Park)'), findsOneWidget);

    // Outro jogo: a marca dele, sem o GO Park; a escolha some.
    await choose(tester, 'ot', 'Sc (3) · Scarlet');
    expect(find.text('Marca de origem: SV, do jogo do OT'), findsOneWidget);
    expect(goPark, findsNothing);
    await choose(tester, 'ot', "Lgp (2) · Let's Go Pikachu");
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Veio do GO pelo GO Park'),
          )
          .value,
      isFalse,
    );
    await tester.tap(goPark);
    await tester.pumpAndSettle();
    // Sem jogo: a escolha (o GO do GO Park) fica.
    await choose(tester, 'ot', 'Ash (123456)');
    expect(field, findsOneWidget);

    await tester.tap(find.text('Salvar e depositar'));
    await tester.pumpAndSettle();
    final draft =
        verify(() => repository.create(captureAny())).captured.single
            as SpecimenDraft;
    expect((draft.ot, draft.markChoice), (12, 'go'));
  });

  testWidgets('alfa só com a marca e a forma que permitem (#362)', (
    tester,
  ) async {
    await pumpForm(
      tester,
      size: const Size(400, 2400),
      overrides: [
        alphaAllowedProvider.overrideWithValue(
          // Na regra real, Hisui e Lumiose; aqui, uma marca do topo da lista.
          (formId, mark) => mark == 'gba',
        ),
      ],
    );
    await tester.pumpAndSettle();
    final alpha = find.widgetWithText(SwitchListTile, 'Alfa');
    final error = find.text(
      'Alfa só em Legends: Arceus e Legends: Z-A, nas formas que podem ser '
      'alfa.',
    );
    FilledButton save() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Salvar e depositar'),
    );
    // Sem marca: não pode ser alfa, o switch nem aparece.
    expect(alpha, findsNothing);

    await choose(tester, 'mark-choice', 'GBA');
    await tester.ensureVisible(alpha);
    await tester.tap(alpha);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(alpha).value, isTrue);
    expect(error, findsNothing);
    expect(save().onPressed, isNotNull);

    // Trocou a marca com o alfa ligado: erro e salvar bloqueado.
    await choose(tester, 'mark-choice', 'XY/ORAS');
    expect(error, findsOneWidget);
    expect(save().onPressed, isNull);
    await tester.tap(alpha);
    await tester.pumpAndSettle();
    expect(alpha, findsNothing);
    expect(save().onPressed, isNotNull);
  });

  testWidgets('OT de um jogo em cuja pokédex ele não está: só avisa', (
    tester,
  ) async {
    when(repository.fetchTrainers).thenAnswer(
      (_) async => const [
        Trainer(id: 12, name: 'Ash', trainerId: '123456', version: 'scarlet'),
        Trainer(
          id: 13,
          name: 'Rei',
          trainerId: '333333',
          version: 'brilliant-diamond',
        ),
      ],
    );
    await pumpForm(
      tester,
      overrides: [
        originFitsProvider.overrideWithValue(
          (formId, version) => version != 'brilliant-diamond',
        ),
      ],
    );
    await tester.pumpAndSettle();
    final warning = find.textContaining(
      'não está na pokédex de Brilliant Diamond',
    );
    expect(warning, findsNothing);

    await choose(tester, 'ot', 'Rei (333333) · Brilliant Diamond');
    expect(warning, findsOneWidget);
    expect(find.textContaining('Dá para salvar assim mesmo'), findsOneWidget);

    await choose(tester, 'ot', 'Ash (123456) · Scarlet');
    expect(warning, findsNothing);
  });

  testWidgets('em inglês: campos, opções e o registro da caçada', (
    tester,
  ) async {
    await pumpForm(tester, locale: english);
    await tester.pumpAndSettle();
    expect(find.text('New Bulbasaur'), findsOneWidget);
    expect(find.text('Nickname'), findsOneWidget);
    expect(find.text('Original trainer (OT)'), findsOneWidget);
    // OT sem jogo: a marca de origem para escolher (#360).
    expect(find.text('Origin mark'), findsOneWidget);
    expect(find.textContaining('The OT has no game'), findsOneWidget);
    expect(find.text('Hunt record'), findsOneWidget);
    expect(find.text('Optional: method, count, start and post'), findsOne);
    expect(find.text('Save and deposit'), findsOneWidget);
  });

  testWidgets('preenche tudo e salva', (tester) async {
    when(() => repository.create(any())).thenAnswer(
      (invocation) async => Specimen(
        id: 99,
        form: (invocation.positionalArguments.first as SpecimenDraft).form,
      ),
    );
    final results = await pumpForm(tester);
    await tester.pumpAndSettle();
    // Shiny e alfa com os ícones do HOME, cada um no seu switch.
    for (final (icon, title) in [
      (find.byType(ShinyIcon), 'Shiny'),
      (find.byType(AlphaIcon), 'Alfa'),
    ]) {
      expect(
        find.descendant(
          of: find.widgetWithText(SwitchListTile, title),
          matching: icon,
        ),
        findsOneWidget,
      );
    }

    await tester.enterText(find.byType(TextField).first, ' Bulba ');
    await choose(tester, 'ability', 'Chlorophyll (oculta)');
    await choose(tester, 'gender', 'Macho');
    await choose(tester, 'nature', 'Adamant');
    await choose(tester, 'language', 'Português brasileiro');
    await choose(tester, 'pokeball', 'Poké Ball');
    await choose(tester, 'ot', 'Ash (123456)');
    await choose(tester, 'ot', '—');
    await choose(tester, 'ot', 'Ash (123456)');
    // OT sem jogo: a marca é escolhida (#360).
    await choose(tester, 'mark-choice', 'GBA');
    await tester.tap(find.text('Shiny'));
    await tester.tap(find.text('Alfa'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'obs');

    await tester.tap(find.text('Data de captura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Não informada'), findsNothing);
    // Cancelar o seletor mantém a data.
    await tester.tap(find.text('Data de captura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salvar e depositar'));
    await tester.pumpAndSettle();
    final draft =
        verify(() => repository.create(captureAny())).captured.single
            as SpecimenDraft;
    expect(draft.nickname, 'Bulba');
    expect(draft.ability, 'chlorophyll');
    expect(draft.gender, 'male');
    expect(draft.ot, 12);
    expect(draft.isShiny, false);
    expect(draft.isAlpha, true);
    expect(draft.markChoice, 'gba');
    expect(draft.capturedAt, isNotNull);
    expect(draft.observation, 'obs');
    expect(results.single!.id, 99);
  });

  testWidgets('registro da caçada: só com Shiny, e vai no cadastro', (
    tester,
  ) async {
    when(() => repository.create(any()))
        .thenAnswer((_) async => const Specimen(id: 99, form: 1));
    await pumpForm(tester);
    await tester.pumpAndSettle();
    final section = find.text('Registro da caçada');
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('field-hunt-count')),
      '42',
    );
    await tester.tap(find.text('Shiny'));
    await tester.pumpAndSettle();
    expect(section, findsNothing);
    await tester.tap(find.text('Shiny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar e depositar'));
    await tester.pumpAndSettle();
    final draft =
        verify(() => repository.create(captureAny())).captured.single
            as SpecimenDraft;
    expect(draft.hunt?.count, 42);
    expect(draft.hunt?.unit, 'encounters');
    // O início vem vazio no registro direto (#294).
    expect(draft.hunt?.startedAt, isNull);
  });

  testWidgets('cadastro direto: é o fim da caçada? Não e Sim', (tester) async {
    when(() => repository.create(any()))
        .thenAnswer((_) async => const Specimen(id: 99, form: 1));
    final hunts = FakeBackend.seeded();
    final open = await hunts.saveShinyHunt(
      ShinyHunt(id: 0, form: 1, count: 30, startedAt: DateTime(2026, 9)),
    );
    await pumpForm(tester, hunts: hunts);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hunt-question')), findsOne);
    await tester.tap(find.text('Não'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hunt-question')), findsNothing);

    // Reabre: Sim traz os dados e encerra a caçada ao salvar.
    await tester.pumpWidget(const SizedBox());
    await pumpForm(tester, hunts: hunts);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sim'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hunt-question')), findsNothing);
    await tester.tap(find.text('Salvar e depositar'));
    await tester.pumpAndSettle();
    final draft =
        verify(() => repository.create(captureAny())).captured.single
            as SpecimenDraft;
    expect(draft.hunt?.count, 30);
    expect(await hunts.fetchShinyHunts(), isNot(contains(open)));
    expect(await hunts.fetchShinyHunts(), isEmpty);
  });

  testWidgets('novo treinador fica selecionado e vai no cadastro', (
    tester,
  ) async {
    when(repository.fetchVersions).thenAnswer((_) async => const []);
    when(() => repository.createTrainer(name: 'Red', trainerId: '1996'))
        .thenAnswer(
          (_) async => const Trainer(id: 13, name: 'Red', trainerId: '1996'),
        );
    when(() => repository.create(any()))
        .thenAnswer((invocation) async => const Specimen(id: 1, form: 1));
    await pumpForm(tester);
    await tester.pumpAndSettle();

    // Pela folha do OT (#409), "Novo treinador…" no fim; cancelar não muda
    // nada.
    await tester.tap(find.byKey(const ValueKey('field-ot')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo treinador…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Red (1996)'), findsNothing);

    await tester.tap(find.byTooltip('Novo treinador'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Red');
    await tester.enterText(
      find.widgetWithText(TextField, 'ID do treinador'),
      '1996',
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    // O select de OT já mostra o treinador criado.
    expect(find.text('Red (1996)'), findsOneWidget);

    await tester.tap(find.text('Salvar e depositar'));
    await tester.pumpAndSettle();
    final draft =
        verify(() => repository.create(captureAny())).captured.single
            as SpecimenDraft;
    expect(draft.ot, 13);
  });

  testWidgets('erro de validação aparece no campo', (tester) async {
    when(() => repository.create(any())).thenThrow(
      const ValidationFailure({
        'nickname': [Problem.blank()],
      }),
    );
    await pumpForm(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar e depositar'));
    await tester.pumpAndSettle();
    expect(find.text('Este campo não pode ser em branco.'), findsNWidgets(2));
  });

  testWidgets('falha de rede mostra mensagem geral', (tester) async {
    when(() => repository.create(any())).thenThrow(const NotFoundFailure());
    await pumpForm(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar e depositar'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Não encontrado.'), findsOneWidget);
  });

  testWidgets('forma shiny-locked e erro de carregamento com retry', (
    tester,
  ) async {
    var calls = 0;
    when(() => repository.fetchForm(1)).thenAnswer((_) async {
      if (calls++ == 0) throw const DataFailure(Problem.invalidData());
      return FormDetail.fromJson({...formDetailJson, 'is_shinylocked': true});
    });
    await pumpForm(tester);
    await tester.pumpAndSettle();
    expect(find.text('Dados inválidos.'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text(_lockedText), findsOneWidget);
  });

  group('shiny locked (#446)', () {
    SwitchListTile shinySwitch(WidgetTester tester) =>
        tester.widget(find.widgetWithText(SwitchListTile, 'Shiny'));

    setUp(() {
      when(() => repository.fetchForm(1)).thenAnswer(
        (_) async =>
            FormDetail.fromJson({...formDetailJson, 'is_shinylocked': true}),
      );
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('cadastro novo: Shiny desligado e travado ($size)', (
        tester,
      ) async {
        // O pumpForm abre com initialShiny: true, como uma casa shiny.
        await pumpForm(tester, size: size);
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.widgetWithText(SwitchListTile, 'Shiny'),
          find.byType(ListView),
          const Offset(0, -200),
        );
        expect(find.text(_lockedText), findsOneWidget);
        expect(shinySwitch(tester).value, false);
        expect(shinySwitch(tester).onChanged, isNull);
        expect(find.text('Registro da caçada'), findsNothing);
      });
    }

    testWidgets('shiny que já existia: desliga, mas não religa', (
      tester,
    ) async {
      when(() => repository.fetchSpecimen(1))
          .thenAnswer((_) async => Specimen.fromJson(specimenJson));
      await pumpForm(tester, specimenId: 1);
      await tester.pumpAndSettle();
      expect(shinySwitch(tester).value, true);
      await tester.tap(find.widgetWithText(SwitchListTile, 'Shiny'));
      await tester.pumpAndSettle();
      expect(shinySwitch(tester).value, false);
      expect(shinySwitch(tester).onChanged, isNull);
    });

    testWidgets('a recusa do backend aparece no topo, em inglês', (
      tester,
    ) async {
      when(() => repository.fetchSpecimen(1))
          .thenAnswer((_) async => Specimen.fromJson(specimenJson));
      when(() => repository.update(1, any())).thenThrow(
        const ValidationFailure({
          'is_shiny': [Problem.shinyLocked()],
        }),
      );
      await pumpForm(tester, specimenId: 1, locale: english);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "This form is shiny locked: there is no shiny of it. If that's not "
          'the case, turn the lock off in Settings → Shiny locks.',
        ),
        findsNWidgets(2),
      );
    });
  });

  testWidgets('erro nas opções ou treinadores também vira ErrorView', (
    tester,
  ) async {
    when(repository.fetchOptions)
        .thenThrow(const DataFailure(Problem.invalidData()));
    await pumpForm(tester);
    await tester.pumpAndSettle();
    expect(find.text('Tentar novamente'), findsOneWidget);
  });

  testWidgets('erro nos treinadores', (tester) async {
    when(repository.fetchTrainers)
        .thenThrow(const DataFailure(Problem.invalidData()));
    await pumpForm(tester);
    await tester.pumpAndSettle();
    expect(find.text('Tentar novamente'), findsOneWidget);
  });

  group('gênero da forma (#408)', () {
    void withForm(Map<String, dynamic> json) {
      when(() => repository.fetchForm(1)).thenAnswer(
        (_) async => FormDetail.fromJson({...formDetailJson, ...json}),
      );
      when(repository.fetchOptions).thenAnswer(
        (_) async => SpecimenOptions.fromJson({
          ...optionsJson,
          'gender': [
            {'value': 'male', 'label': 'Macho'},
            {'value': 'female', 'label': 'Fêmea'},
            {'value': 'genderless', 'label': 'Sem gênero'},
          ],
        }),
      );
    }

    const alcremie = {
      'name': 'alcremie-rainbow-swirl-strawberry-sweet',
      'form_name': 'rainbow-swirl-strawberry-sweet',
      'gender_rate': 8,
    };
    const magnemite = {'name': 'magnemite', 'gender_rate': -1};

    testWidgets('macho ou fêmea: só os dois, com ♂/♀', (tester) async {
      withForm(const {'gender_rate': 4});
      await pumpForm(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('field-gender')));
      await tester.pumpAndSettle();
      expect(find.text('Macho'), findsWidgets);
      expect(find.text('Fêmea'), findsWidgets);
      expect(find.text('Sem gênero'), findsNothing);
      expect(find.byType(GenderIcon), findsNWidgets(2));
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('um gênero só: já vem travado nele e é salvo '
          '(${size.width.toInt()}px)', (tester) async {
        withForm(alcremie);
        when(() => repository.create(any()))
            .thenAnswer((_) async => const Specimen(id: 1, form: 1));
        await pumpForm(tester, size: size);
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('field-gender'));
        expect(field, findsOneWidget);
        expect(
          find.descendant(of: field, matching: find.text('Fêmea')),
          findsOneWidget,
        );
        expect(find.text('Alcremie é sempre fêmea.'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);
        expect(find.byType(ChoiceSelect).evaluate(), isNot(contains(field)));

        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Salvar e depositar'));
        await tester.pumpAndSettle();
        final draft =
            verify(() => repository.create(captureAny())).captured.single
                as SpecimenDraft;
        expect(draft.gender, 'female');
      });
    }

    testWidgets('sem gênero: travado, sem ícone', (tester) async {
      withForm(magnemite);
      await pumpForm(tester);
      await tester.pumpAndSettle();
      expect(find.text('Sem gênero'), findsOneWidget);
      expect(find.text('Magnemite não tem gênero.'), findsOneWidget);
      expect(find.byType(GenderIcon), findsNothing);
    });

    group('valor antigo impossível', () {
      testWidgets('um só possível: erro já ao abrir e o botão de trocar', (
        tester,
      ) async {
        withForm(magnemite);
        when(() => repository.fetchSpecimen(1)).thenAnswer(
          (_) async => Specimen.fromJson({...specimenJson, 'gender': 'male'}),
        );
        when(() => repository.update(1, any()))
            .thenAnswer((_) async => const Specimen(id: 1, form: 1));
        await pumpForm(tester, specimenId: 1);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Magnemite não tem gênero. Este valor veio de antes da validação.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Trocar para Sem gênero'));
        await tester.pumpAndSettle();
        expect(find.text('Magnemite não tem gênero.'), findsOneWidget);
        expect(find.byKey(const ValueKey('gender-fix')), findsNothing);

        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Salvar'));
        await tester.pumpAndSettle();
        final draft =
            verify(() => repository.update(1, captureAny())).captured.single
                as SpecimenDraft;
        expect(draft.gender, 'genderless');
      });

      testWidgets('dois possíveis: só o erro, e o select troca', (
        tester,
      ) async {
        withForm(const {'gender_rate': 4});
        when(() => repository.fetchSpecimen(1)).thenAnswer(
          (_) async =>
              Specimen.fromJson({...specimenJson, 'gender': 'genderless'}),
        );
        await pumpForm(tester, specimenId: 1);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bulbasaur é macho ou fêmea. '
            'Este valor veio de antes da validação.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('gender-fix')), findsNothing);
        await choose(tester, 'gender', 'Fêmea');
        expect(find.textContaining('antes da validação'), findsNothing);
      });
    });

    testWidgets('em inglês e com o macho travado', (tester) async {
      withForm(const {'name': 'tauros', 'gender_rate': 0});
      await pumpForm(tester, locale: english);
      await tester.pumpAndSettle();
      expect(find.text('Tauros is always male.'), findsOneWidget);
    });

    testWidgets('erro de validação no campo travado', (tester) async {
      withForm(alcremie);
      when(() => repository.create(any())).thenThrow(
        const ValidationFailure({
          'gender': [Problem.impossibleGender(1)],
        }),
      );
      await pumpForm(tester);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar e depositar'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(
        find.text('Este gênero não é possível para 1 espécime.'),
        findsWidgets,
      );
    });
  });

  group('idioma do save (#411)', () {
    const bd = Trainer(
      id: 20,
      name: 'Victoria Nunes',
      trainerId: '654321',
      version: 'brilliant-diamond',
    );
    const sc = Trainer(
      id: 21,
      name: 'Victor',
      trainerId: '1',
      version: 'scarlet',
    );
    const ash = Trainer(id: 12, name: 'Ash', trainerId: '123456');

    setUp(() {
      when(repository.fetchTrainers)
          .thenAnswer((_) async => const [ash, bd, sc]);
      when(repository.fetchSaves).thenAnswer(
        (_) async => const [
          Save(id: 1, trainer: bd, label: 'Switch Lite', language: 'en'),
          Save(id: 2, trainer: sc),
        ],
      );
      when(repository.fetchOptions).thenAnswer(
        (_) async => SpecimenOptions.fromJson({
          ...optionsJson,
          'language': [
            {'value': 'en', 'label': 'Inglês'},
            {'value': 'ja', 'label': 'Japonês'},
          ],
        }),
      );
      when(() => repository.create(any()))
          .thenAnswer((_) async => const Specimen(id: 1, form: 1));
    });

    String? language(WidgetTester tester) => tester
        .widget<ChoiceSelect>(find.byKey(const ValueKey('field-language')))
        .value;

    testWidgets('o OT traz o idioma; trocar só lembra; não sobrescreve', (
      tester,
    ) async {
      await pumpForm(tester);
      await tester.pumpAndSettle();
      // OT e idioma colados, antes da pokébola.
      final top = tester.getTopLeft;
      expect(
        top(find.byKey(const ValueKey('field-ot'))).dy,
        lessThan(top(find.byKey(const ValueKey('field-language'))).dy),
      );
      expect(
        top(find.byKey(const ValueKey('field-language'))).dy,
        lessThan(top(find.byKey(const ValueKey('field-pokeball'))).dy),
      );

      await choose(tester, 'ot', 'Victoria Nunes (654321) · Brilliant Diamond');
      expect(language(tester), 'en');
      expect(
        find.text('Do save Brilliant Diamond · Switch Lite.'),
        findsOneWidget,
      );

      await choose(tester, 'language', 'Japonês');
      expect(
        find.text('Diferente do save (Inglês): ok para troca ou evento.'),
        findsOneWidget,
      );

      // Save sem idioma: ensina onde configurar; o Japonês fica.
      await choose(tester, 'ot', 'Victor (1) · Scarlet');
      expect(language(tester), 'ja');
      expect(
        find.text(
          'O save Scarlet · Victor (1) ainda não tem idioma; '
          'defina em Ajustes › Meus saves.',
        ),
        findsOneWidget,
      );

      // OT sem save: nada embaixo. Idioma limpo: o OT não preenche nada.
      await choose(tester, 'ot', 'Ash (123456)');
      expect(find.textContaining('save'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('field-language')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, '—'));
      await tester.pumpAndSettle();
      await choose(tester, 'ot', 'Victor (1) · Scarlet');
      expect(language(tester), isNull);
      expect(find.textContaining('ainda não tem idioma'), findsOneWidget);
      await choose(tester, 'ot', 'Victoria Nunes (654321) · Brilliant Diamond');
      expect(language(tester), 'en');

      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar e depositar'));
      await tester.pumpAndSettle();
      final draft =
          verify(() => repository.create(captureAny())).captured.single
              as SpecimenDraft;
      expect(draft.language, 'en');
      expect(draft.ot, 20);
    });

    testWidgets('a caçada do save traz o idioma', (tester) async {
      final hunts = FakeBackend.seeded();
      await hunts.saveShinyHunt(
        ShinyHunt(
          id: 0,
          form: 1,
          save: 1,
          count: 30,
          startedAt: DateTime(2026, 9),
        ),
      );
      await pumpForm(tester, hunts: hunts);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sim'));
      await tester.pumpAndSettle();
      expect(language(tester), 'en');

      // Com um idioma já escolhido, a caçada não o troca.
      await tester.pumpWidget(const SizedBox());
      await pumpForm(tester, hunts: hunts);
      await tester.pumpAndSettle();
      await choose(tester, 'language', 'Japonês');
      await tester.tap(find.text('Sim'));
      await tester.pumpAndSettle();
      expect(language(tester), 'ja');
    });
  });

  group('edição', () {
    final existing = Specimen.fromJson({
      ...specimenJson,
      'nickname': 'Bulba',
      'observation': 'obs antiga',
      'mark_choice': 'go',
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('vem preenchido e salva com update '
          '(${size.width.toInt()}px)', (tester) async {
        when(() => repository.fetchSpecimen(1))
            .thenAnswer((_) async => existing);
        when(() => repository.update(1, any())).thenAnswer(
          (invocation) async => existing.copyWith(nickname: 'Saura'),
        );
        final results = await pumpForm(tester, specimenId: 1, size: size);
        await tester.pumpAndSettle();
        expect(find.text('Editar espécime'), findsOneWidget);
        expect(find.text('Bulba'), findsOneWidget);
        expect(find.text('Overgrow'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'Saura');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(find.text('obs antiga'), findsOneWidget);
        // OT fora da lista (sem jogo): a marca escolhida, com o ícone.
        expect(find.byType(OriginMarkIcon), findsWidgets);
        await tester.tap(find.text('Salvar'));
        await tester.pumpAndSettle();

        final draft =
            verify(() => repository.update(1, captureAny())).captured.single
                as SpecimenDraft;
        expect(draft.nickname, 'Saura');
        expect(draft.form, 1);
        expect(draft.ability, 'overgrow');
        expect(draft.ot, 7);
        expect(draft.markChoice, 'go');
        verifyNever(() => repository.create(any()));
        expect(results.single!.nickname, 'Saura');
      });
    }

    testWidgets('erro ao carregar o specimen com retry', (tester) async {
      var calls = 0;
      when(() => repository.fetchSpecimen(1)).thenAnswer((_) async {
        if (calls++ == 0) throw const NotFoundFailure();
        return existing;
      });
      await pumpForm(tester, specimenId: 1);
      await tester.pumpAndSettle();
      expect(find.text('Não encontrado.'), findsOneWidget);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.text('Bulba'), findsOneWidget);
    });
  });

  group('data de captura', () {
    Finder dateField() => find.byKey(const ValueKey('field-captured-at'));

    Future<SpecimenDraft> save(WidgetTester tester) async {
      await tester.tap(find.text('Salvar e depositar'));
      await tester.pumpAndSettle();
      return verify(() => repository.create(captureAny())).captured.single
          as SpecimenDraft;
    }

    setUp(() {
      when(() => repository.create(any()))
          .thenAnswer((_) async => const Specimen(id: 1, form: 1));
    });

    testWidgets('PC: digitável no formato do idioma (#208)', (tester) async {
      await pumpForm(tester, platform: TargetPlatform.linux);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: dateField(), matching: find.text('dd/mm/aaaa')),
        findsOneWidget,
      );
      await tester.enterText(dateField(), '23/09/2024');
      await tester.pump();
      expect((await save(tester)).capturedAt, DateTime(2024, 9, 23));
    });

    testWidgets('PC: data inválida ou no futuro não deixa salvar', (
      tester,
    ) async {
      await pumpForm(tester, platform: TargetPlatform.linux);
      await tester.pumpAndSettle();
      await tester.enterText(dateField(), '09/23/2024');
      await tester.pump();
      expect(find.textContaining('Data inválida'), findsOneWidget);
      await tester.enterText(dateField(), '01/01/2100');
      await tester.pump();
      expect(find.text('Data no futuro'), findsOneWidget);

      await tester.tap(find.text('Salvar e depositar'));
      await tester.pumpAndSettle();
      expect(
        find.text('Corrija a data de captura antes de salvar.'),
        findsOneWidget,
      );
      verifyNever(() => repository.create(any()));
    });

    testWidgets('PC: calendário preenche o campo; formato da localização', (
      tester,
    ) async {
      await pumpForm(tester, platform: TargetPlatform.linux);
      await tester.pumpAndSettle();
      // Inválida primeiro: escolher no calendário limpa o erro.
      await tester.enterText(dateField(), '99/99/9999');
      await tester.pump();
      await tester.tap(find.byTooltip('Escolher no calendário'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Data inválida'), findsNothing);
      final text = tester
          .widget<TextField>(
            find.descendant(of: dateField(), matching: find.byType(TextField)),
          )
          .controller!
          .text;
      // dd/mm/aaaa: dia primeiro.
      final now = DateTime.now();
      expect(text, startsWith(now.day.toString().padLeft(2, '0')));
      await tester.enterText(dateField(), '');
      await tester.pump();
      expect((await save(tester)).capturedAt, isNull);
    });

    testWidgets('celular: calendário, exibido no formato do idioma', (
      tester,
    ) async {
      await pumpForm(tester);
      await tester.pumpAndSettle();
      expect(dateField(), findsNothing);
      await tester.tap(find.text('Data de captura'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final now = DateTime.now();
      final local =
          '${now.day.toString().padLeft(2, '0')}/'
          '${now.month.toString().padLeft(2, '0')}/${now.year}';
      expect(find.text(local), findsOneWidget);
    });
  });

  group('Pokébola pelo jogo de origem (#439)', () {
    const balls = {
      'poke-ball': 'Poké Ball',
      'moon-ball': 'Moon Ball',
      'cherish-ball': 'Cherish Ball',
      'great-ball': 'Great Ball',
    };
    // Scarlet: Poké (captura), Moon (ovo), Cherish (não confirmada);
    // a marca SV também tem a Great como presente.
    Map<String, BallPath>? rule({String? version, String? mark}) =>
        switch ((version, mark)) {
          ('scarlet', _) => const {
            'poke-ball': BallPath.capture,
            'moon-ball': BallPath.egg,
            'cherish-ball': BallPath.doubt,
          },
          (null, 'paldea') => const {
            'poke-ball': BallPath.capture,
            'great-ball': BallPath.gift,
          },
          _ => null,
        };

    setUp(() {
      when(repository.fetchOptions).thenAnswer(
        (_) async => SpecimenOptions.fromJson({
          ...optionsJson,
          'pokeball': [
            for (final MapEntry(:key, :value) in balls.entries)
              {'value': key, 'label': value},
          ],
        }),
      );
      when(repository.fetchTrainers).thenAnswer(
        (_) async => const [
          Trainer(id: 12, name: 'Ash', trainerId: '123456'),
          Trainer(id: 22, name: 'Sc', trainerId: '3', version: 'scarlet'),
        ],
      );
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('só as possíveis, com o caminho ($size)', (tester) async {
        await pumpForm(
          tester,
          size: Size(size.width, 2400),
          overrides: [originBallsProvider.overrideWithValue(rule)],
        );
        await tester.pumpAndSettle();
        const scope = 'Só as possíveis em Scarlet, o jogo do OT.';
        // Sem OT nem marca: todas, sem a linha do escopo.
        expect(find.text(scope), findsNothing);

        await choose(tester, 'ot', 'Sc (3) · Scarlet');
        expect(find.text(scope), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('field-pokeball')));
        await tester.pumpAndSettle();
        expect(find.text('Moon Ball'), findsWidgets);
        expect(find.text('Só por ovo'), findsOneWidget);
        expect(find.text('Presente ou evento, não confirmado'), findsOneWidget);
        expect(find.text('Great Ball'), findsNothing);
        await tester.tap(find.text('Moon Ball').last);
        await tester.pumpAndSettle();

        // Sem OT, a marca decide: escolhida antes da bola.
        await choose(tester, 'ot', 'Ash (123456)');
        await choose(tester, 'mark-choice', 'SV');
        // A Moon Ball ficou impossível com a marca: o erro, sem o "de antes".
        expect(
          find.text('A Moon Ball não é possível com a marca SV.'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('field-pokeball')));
        await tester.pumpAndSettle();
        expect(find.text('Só presente ou evento'), findsOneWidget);
        await tester.tap(find.text('Great Ball').last);
        await tester.pumpAndSettle();
        expect(find.text('Só as possíveis com a marca SV.'), findsOneWidget);
      });
    }

    testWidgets('valor de antes: o erro em inglês, até trocar', (tester) async {
      when(() => repository.fetchSpecimen(1)).thenAnswer(
        (_) async => Specimen.fromJson({
          ...specimenJson,
          'ot': 22,
          'pokeball': 'great-ball',
        }),
      );
      await pumpForm(
        tester,
        specimenId: 1,
        locale: english,
        size: const Size(400, 2400),
        overrides: [originBallsProvider.overrideWithValue(rule)],
      );
      await tester.pumpAndSettle();
      const error =
          "Great Ball isn't possible in Scarlet, the OT's game. This value "
          'is from before the check: change the ball or the OT.';
      expect(find.text(error), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('field-pokeball')));
      await tester.pumpAndSettle();
      // A impossível continua na lista (é o valor atual).
      expect(find.text('Gift or event, not confirmed'), findsOneWidget);
      expect(find.text('Egg only'), findsOneWidget);
      await tester.tap(find.text('Poké Ball').last);
      await tester.pumpAndSettle();
      expect(find.text(error), findsNothing);
      expect(
        find.text("Only the ones possible in Scarlet, the OT's game."),
        findsOneWidget,
      );
    });
  });
}
