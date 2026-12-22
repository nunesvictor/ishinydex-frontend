import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/presentation/hunts_page.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/species_info.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/start_hunt_sheet.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../fixtures/api_fixtures.dart';
import '../../helpers/helpers.dart';

// Encontro único por save (#458): a ficha, a folha de caçada e o Faltam.

final _form = FormRef.fromJson(
  registeredSlotJson['form'] as Map<String, dynamic>,
);

const _methods = [
  ShinyMethod(id: 'sr', label: 'Soft reset', units: ['resets'], versions: {}),
];

/// Falha ao marcar, depois de ligada.
class _Failing extends FakeBackend {
  bool fail = false;

  @override
  Future<Save> setEncounterUsed(int saveId, int formId, {required bool used}) =>
      fail
      ? throw const NotFoundFailure()
      : super.setEncounterUsed(saveId, formId, used: used);
}

void main() {
  late FakeBackend backend;
  late int victor;
  late int nuzlocke;

  Future<void> setUpBackend(FakeBackend fake) async {
    backend = fake;
    Future<int> save(String name) async {
      final ot = backend.addTrainer(
        name: name,
        trainerId: name,
        version: 'ultra-sun',
      );
      return (await backend.createSave(trainerId: ot)).id;
    }

    victor = await save('Victor');
    nuzlocke = await save('Nuzlocke');
    await backend.setEncounterUsed(victor, _form.id, used: true);
  }

  setUp(() => setUpBackend(FakeBackend.seeded()));

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = compactSize,
    Locale locale = portuguese,
  }) => pumpWidgetApp(
    tester,
    child,
    size: size,
    locale: locale,
    hunts: backend,
    overrides: [
      fakeBackendProvider.overrideWithValue(backend),
      shinyMethodsProvider.overrideWithValue(
        (_, {fromGo = false, formId}) => _methods,
      ),
      huntableInProvider.overrideWithValue((_, _) => true),
      uniqueEncounterProvider.overrideWithValue(
        (formId, version) => formId == _form.id && version == 'ultra-sun',
      ),
    ],
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Save saveOf(List<Save> saves, int id) => saves.firstWhere((s) => s.id == id);

  group('folha de caçada', () {
    for (final size in [compactSize, expandedSize]) {
      testWidgets('o save gasto fica desabilitado; o aviso marca ($size)', (
        tester,
      ) async {
        await pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showHuntSheet(context, form: _form),
                child: const Text('abrir'),
              ),
            ),
          ),
          size: size,
        );
        await tap(tester, find.text('abrir'));
        await tap(tester, find.byKey(const ValueKey('field-hunt-save')));
        expect(find.text('Encontro único já usado neste save'), findsOne);
        expect(find.text('Encontro único por save'), findsOne);
        // O gasto não pode ser escolhido.
        await tap(tester, find.textContaining('Victor').last);
        expect(find.byKey(const ValueKey('unique-notice')), findsNothing);
        await tap(tester, find.textContaining('Nuzlocke').last);
        expect(find.byKey(const ValueKey('unique-notice')), findsOne);
        expect(
          find.textContaining('o ${_form.displayName} aparece uma vez só'),
          findsOne,
        );
        await tap(tester, find.text('Já encontrei neste save'));
        expect(saveOf(await backend.fetchSaves(), nuzlocke).usedEncounters, [
          _form.id,
        ]);
        // O save saiu da caçada: sem aviso.
        expect(find.byKey(const ValueKey('unique-notice')), findsNothing);
      });
    }
  });

  group('Pokédex dos jogos', () {
    final games = [
      const GamePokedex(
        versionGroup: 'ultra-sun-ultra-moon',
        versions: ['ultra-sun', 'ultra-moon'],
        entries: [PokedexEntry(label: 'Alola')],
        uniqueIn: ['ultra-sun'],
      ),
    ];

    for (final (size, locale) in [
      (compactSize, portuguese),
      (expandedSize, english),
    ]) {
      testWidgets('o 1, a linha e os switches dos saves ($size)', (
        tester,
      ) async {
        await pump(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: PokedexGames(games, formId: _form.id, species: 'Tornadus'),
            ),
          ),
          size: size,
          locale: locale,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pokedex-icon-unique')),
          findsOneWidget,
        );
        final pt = locale == portuguese;
        expect(
          find.textContaining(
            pt ? 'encontro único por save' : 'one encounter per save',
          ),
          findsOne,
        );
        expect(
          find.text(
            pt
                ? 'Usado: este save sai das caçadas do Tornadus'
                : 'Used: this save leaves the Tornadus hunts',
          ),
          findsOne,
        );
        expect(
          find.text(
            pt
                ? 'Ainda dá para caçar neste save'
                : 'Still huntable in this save',
          ),
          findsOne,
        );
        // Desfazer o do Victor.
        await tap(tester, find.byKey(ValueKey('unique-used-$victor')));
        expect(
          saveOf(await backend.fetchSaves(), victor).usedEncounters,
          isEmpty,
        );
      });
    }

    testWidgets('sem a forma: só o 1, sem switches', (tester) async {
      await pump(tester, Scaffold(body: PokedexGames(games)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pokedex-icon-unique')), findsOne);
      expect(find.byType(SwitchListTile), findsNothing);
    });

    testWidgets('falhou ao marcar: o aviso', (tester) async {
      final failing = _Failing();
      await setUpBackend(failing);
      failing.fail = true;
      await pump(
        tester,
        Scaffold(
          body: PokedexGames(games, formId: _form.id, species: 'Tornadus'),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(ValueKey('unique-used-$nuzlocke')));
      expect(find.text('Não encontrado.'), findsOne);
    });
  });

  testWidgets('Faltam: o 1 nos jogos de encontro único', (tester) async {
    await pump(
      tester,
      const Scaffold(
        body: HuntGames(
          versions: ['ultra-sun', 'ultra-moon'],
          owned: {'ultra-sun', 'ultra-moon'},
          unique: {'ultra-moon'},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('unique-badge')), findsOneWidget);
  });
}
