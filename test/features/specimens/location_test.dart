import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/domain/transfer_rules.dart';
import 'package:ishinydex/features/specimens/presentation/away_page.dart';
import 'package:ishinydex/features/specimens/presentation/location_flow.dart';
import 'package:ishinydex/features/specimens/presentation/saves_page.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:ishinydex/features/specimens/presentation/specimens_page.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/specimen_filters.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/helpers.dart';
import '../../helpers/mocks.dart';

Future<void> _go(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
      .read(routerProvider)
      .go(location);
  await tester.pumpAndSettle();
}

/// Some com o snackbar da ação anterior (ele cobre o botão flutuante).
Future<void> _dismissSnackBar(WidgetTester tester) async {
  ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
      .removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Escolhe a forma da volta ao HOME na lista das possíveis (#456).
Future<void> _pickReturnForm(WidgetTester tester, int id) async {
  await tester.tap(find.byKey(ValueKey('return-form-$id')));
  await tester.pumpAndSettle();
}

const _changed = 'Evoluiu ou mudou de forma…';

const _save = Save(
  id: 1,
  label: 'Switch',
  trainer: Trainer(id: 1, name: 'Ash', trainerId: '123456', version: 'scarlet'),
);

/// Os textos em pt-BR, sem montar uma tela.
final AppLocalizations _pt = lookupAppLocalizations(const Locale('pt'));

void main() {
  setUpAll(() => registerFallbackValue(const Keep<String>()));

  test('Save: jogo, título e há quanto tempo', () {
    expect(_save.game, 'Scarlet');
    expect(_save.title, 'Scarlet · Switch');
    expect(_save.copyWith(label: '').title, 'Scarlet · Ash (123456)');
    final today = DateTime(2026, 10, 1, 15);
    expect(_pt.awayFor(DateTime(2026, 10), today: today), 'hoje');
    expect(_pt.awayFor(DateTime(2026, 9, 30), today: today), 'há 1 dia');
    expect(_pt.awayFor(DateTime(2026, 3, 12), today: today), 'há 203 dias');
    expect(daysSince(DateTime(2026, 9, 30)), greaterThan(0));
    expect(locationLabel(ptText, '99', const [_save]), 'Em save #99');
    expect(locationLabel(ptText, '1', const [_save]), 'Em Scarlet · Switch');
    expect(_save.isOneWay, isFalse);
    final frlg = _save.copyWith(
      trainer: _save.trainer.copyWith(version: 'leafgreen'),
    );
    expect(frlg.isOneWay, isTrue);
    final oras = _save.copyWith(
      trainer: _save.trainer.copyWith(version: 'alpha-sapphire'),
    );
    expect(oras.isOneWay, isTrue);
  });

  test('AwayPage.group: por save, o que saiu há mais tempo primeiro', () {
    final za = _save.copyWith(id: 2, label: 'Z-A');
    Specimen at(int id, Save save, DateTime? since) =>
        Specimen(id: id, form: 1, location: save, locationSince: since);
    final groups = AwayPage.group([
      at(1, _save, DateTime(2026, 5)),
      at(2, za, DateTime(2026, 2)),
      at(3, _save, null),
      at(4, _save, DateTime(2026)),
    ]);
    expect(groups.map((g) => g.$1.id), [1, 2]);
    expect(groups.first.$2.map((s) => s.id), [4, 1, 3]);
  });

  testWidgets('painel do slot: enviar para jogo e trazer de volta', (
    tester,
  ) async {
    final backend = await pumpFullApp(tester);
    await _go(tester, Routes.dex(1, boxId: 1, slotId: 1));

    await tapMoreAction(tester, 'Enviar para jogo…');
    expect(find.text('Enviar para qual save?'), findsOneWidget);
    await _tap(tester, find.text('Scarlet · Switch'));
    expect(find.text('1 espécime enviado para Scarlet · Switch.'), findsOne);
    expect(find.text('Em Scarlet · Switch'), findsOneWidget);
    expect(find.byTooltip('Em Scarlet · Switch'), findsOneWidget); // selo
    expect(find.textContaining('· 1 fora'), findsOneWidget); // box
    final slot = await backend.fetchSlot(1);
    expect(slot.specimen!.location!.id, 1);

    // Desistir do diálogo não muda nada.
    await tapMoreAction(tester, 'Trazer de volta ao HOME');
    await _tap(tester, find.text('Cancelar'));
    expect(find.text('Em Scarlet · Switch'), findsOneWidget);

    await tapMoreAction(tester, 'Trazer de volta ao HOME');
    expect(find.text('Bulbasaur voltou para o HOME'), findsOneWidget);
    await _tap(tester, find.text('Voltou igual'));
    expect(find.text('1 espécime de volta ao HOME.'), findsOneWidget);
    // De volta: na folha, a ação é de novo "Enviar para jogo…".
    await _dismissSnackBar(tester);
    await tester.tap(find.byTooltip('Mais ações'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar para jogo…'), findsOneWidget);
    expect((await backend.fetchSlot(1)).specimen!.location, isNull);
  });

  testWidgets('detalhe: voltou evoluído ou com outra forma (#456)', (
    tester,
  ) async {
    final backend = await pumpFullApp(tester, size: compactSize);
    // Seed: o Ivysaur do Living Dex (slot 62) está no Scarlet. Ivysaur e
    // Bulbasaur trocam entre si só neste teste.
    backend.addFormChanges([1, 2]);
    final id = (await backend.fetchSlot(62)).specimen!.id;
    await _go(tester, Routes.specimen(id));
    expect(find.text('Em Scarlet · Switch'), findsOneWidget);
    expect(find.textContaining('Desde '), findsOneWidget);

    // Só as formas possíveis: a evolução e a do grupo. Fechar não muda nada.
    await tapMoreAction(tester, 'Trazer de volta ao HOME');
    expect(find.textContaining('evoluiu ou mudou de forma'), findsOneWidget);
    await _tap(tester, find.text(_changed));
    expect(find.text('Voltou como qual forma?'), findsOneWidget);
    expect(find.byKey(const ValueKey('return-form-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('return-form-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('return-form-4')), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Em Scarlet · Switch'), findsOneWidget);

    await tapMoreAction(tester, 'Trazer de volta ao HOME');
    await _tap(tester, find.text(_changed));
    await _pickReturnForm(tester, 1);
    expect(find.textContaining('Voltou ao HOME como Bulbasaur'), findsOne);
    final changed = await backend.fetchSpecimen(id);
    expect((changed.form, changed.location, changed.slot), (1, null, null));
    expect((await backend.fetchSlot(62)).isMissing, true);
  });

  testWidgets('LocationTile em inglês, sem e com a data', (tester) async {
    await pumpWidgetApp(
      tester,
      const Scaffold(body: LocationTile(save: _save)),
      locale: english,
    );
    expect(find.text('In Scarlet · Switch'), findsOneWidget);
    expect(find.text('Away from HOME'), findsOneWidget);
    await pumpWidgetApp(
      tester,
      Scaffold(
        body: LocationTile(save: _save, since: DateTime(2026, 10)),
      ),
      locale: english,
    );
    expect(find.textContaining('Since '), findsOneWidget);
  });

  testWidgets('em inglês: Meus saves e Fora do HOME', (tester) async {
    await pumpFullApp(tester, language: AppLanguage.en);
    await _go(tester, Routes.saves);
    expect(find.widgetWithText(AppBar, 'My saves'), findsOneWidget);
    expect(find.text('Add save'), findsOneWidget);
    await tester.tap(find.byTooltip('Save actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await _go(tester, Routes.away);
    expect(find.widgetWithText(AppBar, 'Away from HOME'), findsOneWidget);
  });

  testWidgets('sem saves: explica e abre Meus saves', (tester) async {
    final fake = FakeBackend()..addForm(id: 1, name: 'bulbasaur');
    final dex = fake.addDex(name: 'Dex');
    fake.addBox(dexId: dex, name: 'HOME 1', formIds: [1]);
    final id = fake.addSpecimen(formId: 1);
    await pumpFullApp(tester, size: compactSize, backend: fake);
    await _go(tester, Routes.specimen(id));

    await tapMoreAction(tester, 'Enviar para jogo…');
    expect(find.text('Nenhum save cadastrado'), findsOneWidget);
    await _tap(tester, find.text('Agora não'));
    expect(find.text('Nenhum save cadastrado'), findsNothing);

    await tapMoreAction(tester, 'Enviar para jogo…');
    await _tap(tester, find.text('Abrir Meus saves'));
    expect(find.widgetWithText(AppBar, 'Meus saves'), findsOneWidget);
    expect(find.textContaining('Nenhum save cadastrado.'), findsOneWidget);
  });

  group('save só de ida', () {
    /// O seed com um save do FireRed (só de ida).
    Future<FakeBackend> withFireRed(
      WidgetTester tester, {
      FakeBackend? backend,
      Size size = compactSize,
    }) async {
      final fake = backend ?? FakeBackend.seeded();
      fake.addSave(
        trainerId: fake.addTrainer(
          name: 'Red',
          trainerId: '1996',
          version: 'firered',
        ),
      );
      return await pumpFullApp(tester, size: size, backend: fake);
    }

    for (final size in [compactSize, expandedSize]) {
      testWidgets('Meus saves: numa seção própria (${size.width.toInt()}px)', (
        tester,
      ) async {
        await withFireRed(tester, size: size);
        await _go(tester, Routes.saves);
        expect(find.text('Recebem do HOME'), findsOneWidget);
        expect(find.text('Só enviam para o HOME'), findsOneWidget);
        expect(find.text('Red (1996)'), findsOneWidget);
        expect(find.text('Só envia para o HOME'), findsOneWidget);
        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        expect(top('Pokémon Scarlet'), lessThan(top('Só enviam para o HOME')));
        expect(top('Só enviam para o HOME'), lessThan(top('Pokémon FireRed')));
      });
    }

    testWidgets('Meus saves: só os de ida, sem a seção dos que recebem', (
      tester,
    ) async {
      final fake = FakeBackend()..addForm(id: 1, name: 'bulbasaur');
      await withFireRed(tester, backend: fake);
      await _go(tester, Routes.saves);
      expect(find.text('Recebem do HOME'), findsNothing);
      expect(find.text('Só enviam para o HOME'), findsOneWidget);
      expect(find.byType(Divider), findsNothing);
    });

    testWidgets('adicionar: um treinador do FireRed pode virar save', (
      tester,
    ) async {
      final fake = FakeBackend.seeded()
        ..addTrainer(name: 'Red', trainerId: '1996', version: 'firered');
      await pumpFullApp(tester, size: compactSize, backend: fake);
      await _go(tester, Routes.saves);
      await _tap(tester, find.text('Adicionar save'));
      await _tap(tester, find.text('Red (1996) · FireRed'));
      expect(find.text('FireRed · Red (1996) adicionado.'), findsOneWidget);
      expect(find.text('Só enviam para o HOME'), findsOneWidget);
    });

    testWidgets('destino: não aparece, com a nota no pé', (tester) async {
      await withFireRed(tester, size: expandedSize);
      await _go(tester, Routes.dex(1, boxId: 1, slotId: 1));
      await tapMoreAction(tester, 'Enviar para jogo…');
      expect(find.text('Enviar para qual save?'), findsOneWidget);
      expect(find.text('Scarlet · Switch'), findsWidgets);
      expect(find.text('FireRed · Red (1996)'), findsNothing);
      expect(
        find.text(
          'FireRed não aparece: é um save só de ida, de onde o Pokémon só '
          'vai para o HOME.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('destino: com dois só de ida, a nota lista os dois', (
      tester,
    ) async {
      final fake = FakeBackend.seeded();
      fake.addSave(
        trainerId: fake.addTrainer(
          name: 'Leaf',
          trainerId: '2004',
          version: 'leafgreen',
        ),
      );
      await withFireRed(tester, backend: fake, size: expandedSize);
      await _go(tester, Routes.dex(1, boxId: 1, slotId: 1));
      await tapMoreAction(tester, 'Enviar para jogo…');
      expect(
        find.text(
          'LeafGreen e FireRed não aparecem: são saves só de ida, de onde o '
          'Pokémon só vai para o HOME.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('destino: só saves de ida explica que nenhum recebe', (
      tester,
    ) async {
      final fake = FakeBackend()..addForm(id: 1, name: 'bulbasaur');
      final dex = fake.addDex(name: 'Dex');
      fake.addBox(dexId: dex, name: 'HOME 1', formIds: [1]);
      final id = fake.addSpecimen(formId: 1);
      await withFireRed(tester, backend: fake);
      await _go(tester, Routes.specimen(id));
      await tapMoreAction(tester, 'Enviar para jogo…');
      expect(find.text('Nenhum save que recebe do HOME'), findsOneWidget);
      await _tap(tester, find.text('Agora não'));
    });

    testWidgets('filtro "Onde está": sem o save só de ida', (tester) async {
      await withFireRed(tester);
      await _go(tester, Routes.specimens);
      await _tap(tester, find.byTooltip('Filtros'));
      final scarlet = find.widgetWithText(ChoiceChip, 'Scarlet · Switch');
      await tester.scrollUntilVisible(
        scarlet,
        200,
        scrollable: find
            .descendant(
              of: find.byType(SpecimenFiltersPanel),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scarlet, findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'FireRed · Red (1996)'),
        findsNothing,
      );
    });
  });

  group('Meus saves', () {
    Finder field(String label) => find.widgetWithText(TextField, label);

    Future<void> newTrainer(
      WidgetTester tester,
      String name,
      String id,
      String version,
    ) async {
      await _dismissSnackBar(tester);
      await _tap(tester, find.text('Adicionar save'));
      await _tap(tester, find.text('Novo treinador…'));
      await tester.enterText(field('Nome'), name);
      await tester.enterText(field('ID do treinador'), id);
      await _tap(tester, find.byKey(const ValueKey('field-version')));
      await _tap(tester, find.widgetWithText(ListTile, version));
      await _tap(tester, find.text('Salvar'));
    }

    testWidgets('adicionar, editar e remover', (tester) async {
      final backend = await pumpFullApp(tester, size: compactSize);
      await _go(tester, Routes.settings);
      await _tap(tester, find.text('Meus saves'));
      expect(find.text('Switch · Ash (123456)'), findsOneWidget);
      expect(find.text('Pokémon Legends: Z-A'), findsOneWidget);

      // Fechar a folha sem escolher não cria nada.
      await _tap(tester, find.text('Adicionar save'));
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();

      // Só o Rei (Legends: Arceus) ainda pode virar save.
      await _tap(tester, find.text('Adicionar save'));
      expect(find.text('Ash (654321)'), findsNothing); // sem versão
      await _tap(tester, find.text('Rei (111111) · Legends: Arceus'));
      expect(
        find.text('Legends: Arceus · Rei (111111) adicionado.'),
        findsOneWidget,
      );

      // Sem elegíveis: cadastra um treinador novo.
      await newTrainer(tester, 'Blue', '777', 'Sword');
      expect(find.text('Sword · Blue (777) adicionado.'), findsOneWidget);
      // Jogo que não recebe do HOME: o backend recusa.
      await newTrainer(tester, 'Red', '1', 'Red');
      expect(find.textContaining('Só treinadores de jogos'), findsOneWidget);
      // Desistir do cadastro.
      await _dismissSnackBar(tester);
      await _tap(tester, find.text('Adicionar save'));
      expect(
        find.text('Nenhum treinador de jogo ligado ao HOME.'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Novo treinador…'));
      await _tap(tester, find.text('Cancelar'));
      expect((await backend.fetchSaves()).length, 4);

      Finder menuOf(String title) => find.descendant(
        of: find.widgetWithText(ListTile, title),
        matching: find.byTooltip('Ações do save'),
      );

      // Editar (tela cheia no celular): apelido e Charm; Enter; Cancelar.
      await _tap(tester, menuOf('Switch · Ash (123456)'));
      await _tap(tester, find.text('Editar'));
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Ash (123456) · Scarlet'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('não vale em estáticos, Pokémon Tera e reides'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, ' OLED ');
      await _tap(tester, find.text('Tenho o Shiny Charm'));
      // O idioma do save (#411), com a ajuda embaixo.
      expect(
        find.text('Novos espécimes deste save já vêm com este idioma.'),
        findsOneWidget,
      );
      await _tap(tester, find.byKey(const ValueKey('save-language')));
      await _tap(tester, find.text('Inglês').last);
      await _tap(tester, find.text('Salvar'));
      expect(find.text('OLED · Ash (123456)'), findsOneWidget);
      expect(
        (await backend.fetchSaves()).firstWhere((s) => s.id == 1).language,
        'en',
      );
      expect(
        (await backend.fetchSaves()).firstWhere((s) => s.id == 1).hasShinyCharm,
        isTrue,
      );
      await _tap(tester, menuOf('OLED · Ash (123456)'));
      await _tap(tester, find.text('Editar'));
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      await tester.enterText(find.byType(TextField).first, 'Lite');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Lite · Ash (123456)'), findsOneWidget);
      await _tap(tester, menuOf('Lite · Ash (123456)'));
      await _tap(tester, find.text('Editar'));
      await _tap(tester, find.byTooltip('Cancelar'));
      expect(find.text('Lite · Ash (123456)'), findsOneWidget);
      // O espécime fora do HOME mostra o apelido novo.
      final away = (await backend.fetchSlot(62)).specimen!;
      expect(away.location!.title, 'Scarlet · Lite');

      // Remover: com espécime, recusa; sem, some. Cancelar não remove.
      await _tap(tester, menuOf('Lite · Ash (123456)'));
      await _tap(tester, find.text('Remover'));
      await _tap(tester, find.widgetWithText(TextButton, 'Remover'));
      expect(find.textContaining('ainda tem espécimes'), findsOneWidget);
      await _tap(tester, menuOf('Pokémon Legends: Z-A'));
      await _tap(tester, find.text('Remover'));
      await _tap(tester, find.text('Cancelar'));
      expect(find.text('Pokémon Legends: Z-A'), findsOneWidget);
      await _tap(tester, menuOf('Pokémon Legends: Z-A'));
      await _tap(tester, find.text('Remover'));
      await _tap(tester, find.widgetWithText(TextButton, 'Remover'));
      expect(find.text('Pokémon Legends: Z-A'), findsNothing);
    });

    testWidgets('falhas: lista, treinadores e renomear', (tester) async {
      final repository = MockSpecimenRepository();
      var fail = true;
      when(repository.fetchSaves).thenAnswer((_) async {
        if (fail) throw const NotFoundFailure();
        return const [_save];
      });
      when(repository.fetchTrainers)
          .thenThrow(const DataFailure(Problem.invalidData()));
      when(
        () => repository.updateSave(
          any(),
          label: any(named: 'label'),
          hasShinyCharm: any(named: 'hasShinyCharm'),
          language: any(named: 'language'),
        ),
      ).thenThrow(const DataFailure(Problem.invalidData()));
      await pumpWidgetApp(
        tester,
        const SavesPage(),
        overrides: [specimenRepositoryProvider.overrideWithValue(repository)],
      );
      await tester.pumpAndSettle();
      expect(find.text('Tentar novamente'), findsOneWidget);

      fail = false;
      await _tap(tester, find.text('Tentar novamente'));
      expect(find.text('Switch · Ash (123456)'), findsOneWidget);
      await _tap(tester, find.text('Adicionar save'));
      expect(find.text('Dados inválidos.'), findsOneWidget);
      await _tap(tester, find.byTooltip('Ações do save'));
      await _tap(tester, find.text('Editar'));
      await _tap(tester, find.text('Salvar'));
      expect(find.text('Dados inválidos.'), findsOneWidget);
    });

    testWidgets('editar no PC é um diálogo; FRLG não tem o Charm', (
      tester,
    ) async {
      final backend = await pumpFullApp(tester);
      final ot = backend.addTrainer(
        name: 'Red',
        trainerId: '1996',
        version: 'firered',
      );
      await backend.createSave(trainerId: ot);
      await _go(tester, Routes.settings);
      await _tap(tester, find.text('Meus saves'));
      Finder menuOf(String title) => find.descendant(
        of: find.widgetWithText(ListTile, title),
        matching: find.byTooltip('Ações do save'),
      );

      await _tap(tester, menuOf('Pokémon FireRed'));
      await _tap(tester, find.text('Editar'));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Tenho o Shiny Charm'), findsNothing);
      await _tap(tester, find.widgetWithText(TextButton, 'Cancelar'));

      await _tap(tester, menuOf('Switch · Ash (123456)'));
      await _tap(tester, find.text('Editar'));
      await _tap(tester, find.text('Tenho o Shiny Charm'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Salvar'));
      expect(
        (await backend.fetchSaves()).firstWhere((s) => s.id == 1).hasShinyCharm,
        isTrue,
      );
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('lista vazia explica o que é um save '
          '(${size.width.toInt()}px)', (tester) async {
        final repository = MockSpecimenRepository();
        when(repository.fetchSaves).thenAnswer((_) async => const []);
        await pumpWidgetApp(
          tester,
          const SavesPage(),
          size: size,
          overrides: [specimenRepositoryProvider.overrideWithValue(repository)],
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Nenhum save cadastrado.'), findsOneWidget);
      });
    }
  });

  group('Fora do HOME', () {
    for (final size in [compactSize, expandedSize]) {
      testWidgets('lista por save, abre o detalhe e traz de volta '
          '(${size.width.toInt()}px)', (tester) async {
        await pumpFullApp(tester, size: size);
        await _go(tester, Routes.specimens);
        await _tap(tester, find.byTooltip('Fora do HOME'));
        expect(find.text('Scarlet · Switch'), findsOneWidget);
        expect(find.text('1 Pokémon'), findsOneWidget);
        expect(find.textContaining('#0002 · Saiu há'), findsOneWidget);

        await _tap(tester, find.text('Ivysaur'));
        expect(find.text('Em Scarlet · Switch'), findsOneWidget);
        await _tap(tester, find.byType(BackButton));

        await tester.fling(
          find.byType(ListView),
          const Offset(0, 400),
          1000,
        ); // refresh
        await tester.pumpAndSettle();
        await _tap(tester, find.byTooltip('Trazer de volta ao HOME'));
        await _tap(tester, find.text('Voltou igual'));
        expect(find.text('Todos os seus Pokémon estão no HOME.'), findsOne);
      });
    }

    testWidgets('mais de um no save e erro com "Tentar novamente"', (
      tester,
    ) async {
      final repository = MockSpecimenRepository();
      registerFallbackValue(emptySpecimenQuery);
      var fail = true;
      when(
        () => repository.fetchSpecimens(
          any(),
          page: any(named: 'page'),
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer((_) async {
        if (fail) throw const NotFoundFailure();
        final fake = FakeBackend.seeded();
        final away = (await fake.fetchSlot(62)).specimen!.id;
        final other = (await fake.fetchSlot(61)).specimen!.id;
        await fake.transfer([other], saveId: 1);
        final page = await fake.fetchSpecimens(
          const SpecimenQuery(location: SpecimenQuery.locationAway),
          page: 1,
          pageSize: 500,
        );
        expect(page.results.map((s) => s.id), containsAll([away, other]));
        return page;
      });
      await pumpWidgetApp(
        tester,
        const AwayPage(),
        overrides: [specimenRepositoryProvider.overrideWithValue(repository)],
      );
      await tester.pumpAndSettle();
      fail = false;
      await _tap(tester, find.text('Tentar novamente'));
      expect(find.text('2 Pokémon'), findsOneWidget);
      expect(find.textContaining('Saiu hoje'), findsOneWidget);
    });
  });

  testWidgets('inventário: enviar e trazer em lote; filtro "Onde está"', (
    tester,
  ) async {
    final backend = await pumpFullApp(tester, size: compactSize);
    await _go(tester, Routes.specimens);
    final first = (await backend.fetchSpecimens(
      emptySpecimenQuery,
      page: 1,
      pageSize: 1,
    )).results.single;
    final tile = find.byKey(ValueKey('specimen-${first.id}'));

    /// Abre os filtros e escolhe [label] em "Onde está".
    Future<void> filterBy(String label) async {
      await _dismissSnackBar(tester);
      await _tap(tester, find.byTooltip('Filtros'));
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.scrollUntilVisible(
        chip,
        200,
        scrollable: find
            .descendant(
              of: find.byType(SpecimenFiltersPanel),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _tap(tester, chip);
      await _tap(tester, find.text('Mostrar resultados'));
    }

    Future<void> menu(String label) async {
      await _tap(tester, find.byTooltip('Ações da seleção'));
      await _tap(tester, find.text(label));
    }

    // Desistir na escolha do save mantém a seleção.
    await tester.longPress(tile);
    await tester.pumpAndSettle();
    await menu('Enviar para jogo…');
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('1 selecionado'), findsOneWidget);

    await menu('Enviar para jogo…');
    await _tap(tester, find.text('Scarlet · Switch'));
    expect(find.text('1 espécime enviado para Scarlet · Switch.'), findsOne);
    expect(find.text('1 selecionado'), findsNothing);

    // Filtro: fora do HOME (o do seed e o enviado agora).
    await filterBy('Fora do HOME');
    expect(find.widgetWithText(InputChip, 'Fora do HOME'), findsOneWidget);
    expect(find.byType(SpecimenListTile), findsNWidgets(2));

    await tester.longPress(tile);
    await tester.pumpAndSettle();
    await menu('Trazer de volta ao HOME');
    expect(find.text('1 espécime de volta ao HOME.'), findsOneWidget);
    expect(find.byType(SpecimenListTile), findsOneWidget);

    // Um save específico; o X do chip limpa.
    await filterBy('Scarlet · Switch');
    expect(
      find.widgetWithText(InputChip, 'Em Scarlet · Switch'),
      findsOneWidget,
    );
    await _tap(tester, find.byTooltip('Remover filtro'));
    expect(find.byType(InputChip), findsNothing);
  });

  group('falhas do fluxo', () {
    late MockSpecimenRepository repository;

    setUp(() {
      repository = MockSpecimenRepository();
      registerFallbackValue(<int>[]);
    });

    Future<void> pump(
      WidgetTester tester, {
      required bool away,
      bool visiting = false,
    }) => pumpWidgetApp(
      tester,
      // As ações da folha "Mais ações", em botões.
      Scaffold(
        body: Consumer(
          builder: (context, ref, _) => Column(
            children: [
              for (final action in locationActions(
                context,
                ref,
                id: 7,
                name: 'Bulba',
                away: away,
                visiting: visiting,
              ))
                TextButton(
                  onPressed: action.enabled ? action.onSelected : null,
                  child: Text(action.label),
                ),
            ],
          ),
        ),
      ),
      overrides: [specimenRepositoryProvider.overrideWithValue(repository)],
    );

    testWidgets('Champions: visitar e voltar, com falha', (tester) async {
      var fail = false;
      when(
        () => repository.setChampionsVisit(
          any(),
          visiting: any(named: 'visiting'),
        ),
      ).thenAnswer((_) async {
        if (fail) throw const DataFailure(Problem.invalidData());
        return const Specimen(id: 7, form: 1);
      });
      await pump(tester, away: false);
      expect(find.text('Voltou do Champions'), findsNothing);
      await _tap(tester, find.text('Visitar o Champions'));
      verify(() => repository.setChampionsVisit(7, visiting: true)).called(1);
      expect(find.text('Visitando o Champions.'), findsOne);

      await pump(tester, away: false, visiting: true);
      expect(find.text('Visitar o Champions'), findsNothing);
      final send = find.widgetWithText(TextButton, 'Enviar para jogo…');
      expect(tester.widget<TextButton>(send).onPressed, isNull);
      await _tap(tester, find.text('Voltou do Champions'));
      expect(find.text('Voltou do Champions.'), findsOne);
      fail = true;
      await _tap(tester, find.text('Voltou do Champions'));
      expect(find.text('Dados inválidos.'), findsOne);
    });

    testWidgets('plural e save sem marca de origem', (tester) async {
      final noMark = _save.copyWith(
        trainer: _save.trainer.copyWith(version: 'red'),
      );
      when(repository.fetchSaves).thenAnswer((_) async => [noMark]);
      when(() => repository.transfer(any(), saveId: any(named: 'saveId')))
          .thenAnswer((_) async => 3);
      await pump(tester, away: false);

      await _tap(tester, find.text('Enviar para jogo…'));
      expect(find.byIcon(Icons.flight_takeoff), findsWidgets);
      await _tap(tester, find.text('Red · Switch'));
      expect(find.text('3 espécimes enviados para Red · Switch.'), findsOne);

      when(() => repository.fetchReturnForms(any()))
          .thenAnswer((_) async => const []);
      await pump(tester, away: true);
      await _tap(tester, find.text('Trazer de volta ao HOME'));
      await _tap(tester, find.text('Voltou igual'));
      expect(find.text('3 espécimes de volta ao HOME.'), findsOneWidget);
    });

    testWidgets("destino: Let's Go desabilitado e aviso da pokédex", (
      tester,
    ) async {
      final lgpe = _save.copyWith(
        id: 2,
        trainer: _save.trainer.copyWith(version: 'lets-go-pikachu'),
      );
      when(repository.fetchSaves).thenAnswer((_) async => [_save, lgpe]);
      var ids = [7];
      var outside = 1;
      await pumpWidgetApp(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => pickSave(context, ref, ids),
              child: const Text('Enviar'),
            ),
          ),
        ),
        overrides: [
          specimenRepositoryProvider.overrideWithValue(repository),
          transferCheckProvider.overrideWithValue(
            (ids, save) => save.id == lgpe.id
                ? TransferCheck(
                    blocked: [
                      for (final id in ids)
                        (
                          id: id,
                          name: 'P$id',
                          problem: const Problem.letsGoOnly(),
                        ),
                    ],
                  )
                : TransferCheck(movable: ids, outside: outside),
          ),
        ],
      );

      await _tap(tester, find.text('Enviar'));
      expect(find.textContaining('Fora da pokédex de Scarlet'), findsOne);
      expect(find.textContaining('(GO Park)'), findsOneWidget);
      // Desabilitado: tocar não escolhe.
      await _tap(tester, find.text("Let's Go Pikachu · Switch"));
      expect(find.text('Enviar para qual save?'), findsOneWidget);

      Future<void> reopen() async {
        Navigator.of(tester.element(find.text('Enviar para qual save?'))).pop();
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Enviar'));
      }

      ids = [7, 8];
      outside = 2;
      await reopen();
      expect(find.textContaining('2 fora da pokédex de Scarlet'), findsOne);
      outside = 0;
      await reopen();
      expect(find.textContaining('fora da pokédex'), findsNothing);
    });

    testWidgets('destino: contagens, avisos e envio parcial confirmado', (
      tester,
    ) async {
      when(repository.fetchSaves).thenAnswer((_) async => [_save]);
      when(
        () => repository.transfer(any(), saveId: any(named: 'saveId')),
      ).thenAnswer((i) async => (i.positionalArguments.first as List).length);
      var ids = [7, 8, 9];
      var check = const TransferCheck(
        movable: [8, 9],
        blocked: [(id: 7, name: 'Spinda', problem: Problem.spindaNotInBdsp())],
        warnings: [(id: 9, name: 'Mewtwo', problem: Problem.goNeedsForm())],
        outside: 1,
      );
      await pumpWidgetApp(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => sendToGame(context, ref, ids),
              child: const Text('Enviar'),
            ),
          ),
        ),
        overrides: [
          specimenRepositoryProvider.overrideWithValue(repository),
          transferCheckProvider.overrideWithValue((_, _) => check),
        ],
      );

      await _tap(tester, find.text('Enviar'));
      expect(
        find.textContaining(
          '1 não pode ir · 1 com aviso · 1 fora da pokédex de Scarlet',
        ),
        findsOne,
      );
      await _tap(tester, find.text('Scarlet · Switch'));
      expect(find.text('Enviar 2 de 3 para Scarlet · Switch?'), findsOne);
      expect(find.text('Spinda: O Spinda não vai para o BDSP'), findsOne);
      expect(
        find.text('Mewtwo: Do GO: só entra se o save já obteve essa forma'),
        findsOne,
      );
      await _tap(tester, find.text('Cancelar'));
      verifyNever(
        () => repository.transfer(any(), saveId: any(named: 'saveId')),
      );

      await _tap(tester, find.text('Enviar'));
      await _tap(tester, find.text('Scarlet · Switch'));
      await _tap(tester, find.text('Enviar os 2'));
      verify(() => repository.transfer([8, 9], saveId: 1)).called(1);
      expect(
        find.text('2 espécimes enviados para Scarlet · Switch.'),
        findsOne,
      );

      // Só um vai, sem aviso: "Enviar 1".
      check = const TransferCheck(
        movable: [8],
        blocked: [
          (id: 7, name: 'A', problem: Problem.spindaNotInBdsp()),
          (id: 9, name: 'B', problem: Problem.spindaNotInBdsp()),
        ],
      );
      await _tap(tester, find.text('Enviar'));
      expect(find.textContaining('2 não podem ir'), findsOne);
      await _tap(tester, find.text('Scarlet · Switch'));
      expect(find.text('Vão com aviso'), findsNothing);
      await _tap(tester, find.text('Enviar 1'));
      verify(() => repository.transfer([8], saveId: 1)).called(1);

      // Nenhum vai: o motivo comum, ou um texto geral.
      Future<void> reopen() async {
        Navigator.of(tester.element(find.text('Enviar para qual save?'))).pop();
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Enviar'));
      }

      check = const TransferCheck(
        blocked: [
          (id: 7, name: 'A', problem: Problem.spindaNotInBdsp()),
          (id: 9, name: 'B', problem: Problem.spindaNotInBdsp()),
        ],
      );
      await _tap(tester, find.text('Enviar'));
      expect(find.textContaining('O Spinda não vai'), findsOne);
      check = const TransferCheck(
        blocked: [
          (id: 7, name: 'A', problem: Problem.spindaNotInBdsp()),
          (id: 9, name: 'B', problem: Problem.formStaysInHome()),
        ],
      );
      await reopen();
      expect(find.textContaining('Nenhum deles pode ir'), findsOne);

      // Um só: o motivo ou o aviso dele.
      ids = [9];
      check = const TransferCheck(
        movable: [9],
        warnings: [(id: 9, name: 'Mewtwo', problem: Problem.goNeedsForm())],
      );
      await reopen();
      expect(find.textContaining('Do GO'), findsOne);
      check = const TransferCheck(
        blocked: [(id: 9, name: 'Mewtwo', problem: Problem.formStaysInHome())],
      );
      await reopen();
      expect(find.textContaining('Essa forma não sai'), findsOne);
    });

    testWidgets('enviar: saves e transferência', (tester) async {
      var savesFail = true;
      when(repository.fetchSaves).thenAnswer((_) async {
        if (savesFail) throw const NotFoundFailure();
        return const [_save];
      });
      when(() => repository.transfer(any(), saveId: any(named: 'saveId')))
          .thenThrow(const DataFailure(Problem.invalidData()));
      await pump(tester, away: false);

      await _tap(tester, find.text('Enviar para jogo…'));
      expect(find.text('Não encontrado.'), findsOneWidget);
      savesFail = false;
      await _tap(tester, find.text('Enviar para jogo…'));
      await _tap(tester, find.text('Scarlet · Switch'));
      expect(find.text('Dados inválidos.'), findsOneWidget);
    });

    testWidgets('trazer de volta: igual, evoluído e sem outra forma', (
      tester,
    ) async {
      var forms = <FormRef>[];
      Object? formsFail = const NotFoundFailure();
      when(() => repository.fetchReturnForms(any())).thenAnswer((_) async {
        if (formsFail case final AppFailure failure) throw failure;
        return forms;
      });
      when(() => repository.transfer(any(), saveId: any(named: 'saveId')))
          .thenThrow(const DataFailure(Problem.invalidData()));
      when(() => repository.evolve(any(), formId: any(named: 'formId')))
          .thenThrow(const NotFoundFailure());
      await pump(tester, away: true);

      // Sem as formas possíveis, nem abre o diálogo.
      await _tap(tester, find.text('Trazer de volta ao HOME'));
      expect(find.text('Não encontrado.'), findsOneWidget);
      expect(find.text('Bulba voltou para o HOME'), findsNothing);

      // Nenhuma forma possível (a Giratina): só "Voltou igual".
      formsFail = null;
      await _tap(tester, find.text('Trazer de volta ao HOME'));
      expect(find.textContaining('volta como está'), findsOneWidget);
      expect(find.text(_changed), findsNothing);
      await _tap(tester, find.text('Voltou igual'));
      expect(find.text('Dados inválidos.'), findsOneWidget);

      forms = (await FakeBackend.seeded().searchForms('ivysaur')).toList();
      await _tap(tester, find.text('Trazer de volta ao HOME'));
      await _tap(tester, find.text(_changed));
      await _pickReturnForm(tester, 2);
      expect(find.text('Não encontrado.'), findsOneWidget);
      // Só o "Voltou igual" transferiu: a troca falhou antes.
      verify(() => repository.transfer([7], saveId: null)).called(1);
    });

    testWidgets('trazer de volta em inglês (#456)', (tester) async {
      final ivysaur = await FakeBackend.seeded().searchForms('ivysaur');
      when(() => repository.fetchReturnForms(any()))
          .thenAnswer((_) async => ivysaur);
      await pumpWidgetApp(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  bringBack(context, ref, specimenId: 7, name: 'Bulba'),
              child: const Text('go'),
            ),
          ),
        ),
        overrides: [specimenRepositoryProvider.overrideWithValue(repository)],
        locale: english,
      );
      await _tap(tester, find.text('go'));
      expect(
        find.textContaining('did it evolve or change form in the game?'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Evolved or changed form…'));
      expect(find.text('Which form did it come back as?'), findsOneWidget);
    });
  });
}
