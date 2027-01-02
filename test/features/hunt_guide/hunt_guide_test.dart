import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/hunt_guide/domain/encounters_data.dart';
import 'package:ishinydex/features/hunt_guide/hunt_guide_providers.dart';
import 'package:ishinydex/features/hunt_guide/presentation/how_to_hunt_tab.dart';
import 'package:ishinydex/features/moves/data/moves_source.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/start_hunt_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/helpers.dart';
import 'hunt_guide_fixture.dart';

const _catalogUrl = 'https://x.github.io/app/catalog/catalog.json';

void main() {
  final data = EncountersData.fromJson(encountersJson());

  group('o arquivo dos encontros', () {
    test('lê o compacto; o malformado fica de fora', () {
      expect(data.places, hasLength(5));
      expect(data.methods.map((m) => m.id), ['walk', 'gift']);
      expect(data.methods.first.labels['pt-BR'], 'Andando');
      expect(data.encounters.keys, [133]);
      expect(data.encounters[133]!['scarlet'], hasLength(5));
      expect(data.encounters[133]!['scarlet']![2].minLevel, isNull);
    });

    test('os lugares de um método, sem repetir; sem nenhum, todos', () {
      expect(data.placesFor(133, 'scarlet', 'random'), [
        'Route 1',
        'Route 2',
        'Lake',
        'Cave',
      ]);
      expect(data.placesFor(133, 'sword', 'soft-reset'), ['Tower']);
      // O Poké Radar (por cima dos encontros): todos os do jogo.
      expect(data.placesFor(133, 'sword', 'poke-radar'), ['Tower']);
      expect(data.placesFor(999, 'sword', 'random'), isEmpty);
      expect(data.allPlaces(133, 'scarlet'), hasLength(4));
      expect(data.allPlaces(133, 'violet'), isEmpty);
    });
  });

  group('as fontes', () {
    test('ao lado do catálogo; no app nativo, dos assets', () async {
      var container = createContainer(
        overrides: [
          envProvider.overrideWithValue(const Env(catalogUrl: _catalogUrl)),
          fakeBackendProvider.overrideWithValue(
            FakeBackend.fromCatalog(huntCatalog()),
          ),
        ],
      );
      final network = container.read(encountersSourceProvider)!;
      expect(
        (network as NetworkMovesSource).url,
        'https://x.github.io/app/catalog/encounters-2026.10.03.json',
      );

      final keys = <String>[];
      container = createContainer(
        overrides: [
          envProvider.overrideWithValue(
            const Env(embeddedCatalog: true, catalogUrl: _catalogUrl),
          ),
          fakeBackendProvider.overrideWithValue(
            FakeBackend.fromCatalog(huntCatalog()),
          ),
          assetTextProvider.overrideWithValue((key) async {
            keys.add(key);
            return jsonEncode(encountersJson());
          }),
        ],
      );
      final loaded = await container.read(encountersProvider.future);
      expect(loaded!.places, data.places);
      expect(keys, ['assets/catalog/encounters-2026.10.03.json']);
    });

    test('sem o arquivo, ou sem catálogo: sem os lugares', () async {
      for (final overrides in [
        [
          envProvider.overrideWithValue(const Env(catalogUrl: _catalogUrl)),
          fakeBackendProvider.overrideWithValue(
            FakeBackend.fromCatalog(huntCatalog(withFile: false)),
          ),
        ],
        [
          envProvider.overrideWithValue(const Env()),
          fakeBackendProvider.overrideWithValue(
            FakeBackend.fromCatalog(huntCatalog()),
          ),
        ],
      ]) {
        final container = createContainer(overrides: overrides);
        expect(container.read(encountersSourceProvider), isNull);
        expect(await container.read(encountersProvider.future), isNull);
      }
    });
  });

  group('o catálogo', () {
    test('os métodos por forma e jogo', () {
      final catalog = huntCatalog();
      expect(catalog.huntMethodsOf(133, 'scarlet'), [
        'random',
        'eggs',
        'masuda',
      ]);
      expect(catalog.huntMethodsOf(133, 'red'), isNull);
      expect(catalog.huntMethodsOf(133, null), isNull);
      expect(catalog.huntMethodsOf(999999, 'scarlet'), isNull);
      expect(catalog.huntMethodsByVersion(134).keys, ['sword']);
      expect(catalog.huntMethodsByVersion(999999), isEmpty);
      expect(catalog.pokemonOfForm(134), 134);
      expect(catalog.encountersFile, 'encounters-2026.10.03.json');
    });

    test('os jogos do guia: do mais novo, o par junto se igual', () {
      final catalog = huntCatalog();
      final games = guideGames(catalog, catalog.huntMethodsByVersion(133));
      expect(games.map((g) => g.versions), [
        ['scarlet', 'violet'],
        ['sword'],
        ['shield'],
      ]);
    });
  });

  group('a aba Como caçar', () {
    late FakeBackend backend;

    setUp(() {
      backend = FakeBackend.fromCatalog(huntCatalog());
    });

    Future<void> pump(
      WidgetTester tester, {
      int formId = 133,
      String? gameHint,
      Size size = compactSize,
      Object? encounters = const _Loaded(),
    }) => pumpWidgetApp(
      tester,
      size: size,
      Scaffold(
        body: SingleChildScrollView(
          child: HowToHuntTab(formId: formId, gameHint: gameHint),
        ),
      ),
      overrides: [
        fakeBackendProvider.overrideWithValue(backend),
        encountersProvider.overrideWith(
          (ref) async => switch (encounters) {
            _Loaded() => data,
            null => null,
            _ => throw StateError('offline'),
          },
        ),
      ],
    );

    for (final size in [compactSize, expandedSize]) {
      testWidgets('o jogo do save primeiro, com o Charm e os lugares ($size)', (
        tester,
      ) async {
        // O save do Scarlet que o backend dos testes já tem, com o Charm.
        final save = (await backend.fetchSaves()).firstWhere(
          (s) => s.trainer.version == 'scarlet',
        );
        await backend.updateSave(save.id, hasShinyCharm: true);
        await pump(tester, size: size);
        await tester.pumpAndSettle();

        expect(find.text('Como caçar · 3 jogos'), findsOne);
        expect(find.text('Scarlet / Violet'), findsOne);
        expect(find.text('O jogo do seu save · Shiny Charm'), findsOne);
        // A linha do método e o resumo recolhido do Shield.
        expect(find.text('Encontro aleatório'), findsNWidgets(2));
        expect(find.text('1/1366 com o Charm'), findsOne);
        expect(find.text('Route 1, Route 2, Lake, +1'), findsOne);
        expect(find.text('Chocando ovos'), findsOne);
        expect(find.text('Ovo com um dos pais de outro idioma'), findsOne);
        // O Charm não conta no Masuda dos testes (sem charm na regra).
        expect(find.text('1/683'), findsOne);
        // Os outros jogos recolhidos, com o resumo.
        expect(
          find.text('Encontro aleatório · Soft reset · 1 local'),
          findsOne,
        );
      });
    }

    testWidgets('"Caçar" abre o Começar caçada com o jogo e o método', (
      tester,
    ) async {
      final ot = backend.addTrainer(
        name: 'Ash',
        trainerId: '1',
        version: 'sword',
      );
      await backend.createSave(trainerId: ot);
      await pump(tester, gameHint: 'sword');
      await tester.pumpAndSettle();
      expect(find.text('O jogo do seu save'), findsOne);
      await tester.tap(
        find.byKey(const ValueKey('hunt-guide-hunt-soft-reset')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HuntSheet), findsOne);
      final sheet = tester.widget<HuntSheet>(find.byType(HuntSheet));
      expect(sheet.method, 'soft-reset');
      expect(sheet.save, isNotNull);
      expect(find.text('Soft reset'), findsWidgets);
    });

    testWidgets('sem save do jogo, sem arquivo: aberto, sem lugares', (
      tester,
    ) async {
      // O Vaporeon só no Sword, e não há save do Sword.
      await pump(tester, formId: 134, encounters: null);
      await tester.pumpAndSettle();
      expect(find.text('O jogo do seu save'), findsNothing);
      expect(find.text('1/4096'), findsOne);
      expect(find.textContaining('Tower'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('hunt-guide-hunt-random')));
      await tester.pumpAndSettle();
      final sheet = tester.widget<HuntSheet>(find.byType(HuntSheet));
      expect(sheet.save, isNull);
    });

    testWidgets('os lugares falham: o aviso e tentar de novo', (tester) async {
      await pump(tester, encounters: 'erro');
      await tester.pumpAndSettle();
      expect(find.text('Não deu para carregar os locais.'), findsOne);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.text('Não deu para carregar os locais.'), findsOne);
    });

    testWidgets('forma sem métodos conhecidos; em inglês', (tester) async {
      await pumpWidgetApp(
        tester,
        locale: english,
        const Scaffold(body: HowToHuntTab(formId: 150)),
        overrides: [fakeBackendProvider.overrideWithValue(backend)],
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          "No known hunting methods for this form in the catalog's games.",
        ),
        findsOne,
      );
    });

    testWidgets('em inglês: o guia', (tester) async {
      await pumpWidgetApp(
        tester,
        locale: english,
        const Scaffold(
          body: SingleChildScrollView(child: HowToHuntTab(formId: 134)),
        ),
        overrides: [
          fakeBackendProvider.overrideWithValue(backend),
          encountersProvider.overrideWith((ref) async => data),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('How to hunt · 1 game'), findsOne);
      // No título recolhido e na linha do método.
      expect(find.text('Random encounters'), findsNWidgets(2));
      expect(find.text('Hunt'), findsOne);
    });
  });
}

/// Os encontros carregados (o padrão dos testes da aba).
class _Loaded {
  const _Loaded();
}
