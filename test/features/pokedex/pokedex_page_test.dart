import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/catalog/data/catalog_loader.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/pokedex/presentation/pokedex_page.dart';
import 'package:ishinydex/features/pokedex/presentation/pokedex_species_page.dart';
import 'package:ishinydex/features/teams/teams_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../fixtures/catalog_fixture.dart';
import '../../helpers/helpers.dart';

final _catalog = Catalog.fromJson(catalogJson(), spriteBase: 'http://s');

Override _withCatalog([Catalog? catalog]) =>
    catalogLoadProvider.overrideWithValue(
      catalog == null
          ? null
          : CatalogLoad(catalog: catalog, elapsed: Duration.zero),
    );

void main() {
  /// Bulbasaur e o Vaporeon de Galar: duas espécies registradas.
  const owned = {1, 10600};

  Future<void> pump(
    WidgetTester tester, {
    Widget page = const PokedexPage(),
    Size size = compactSize,
    Locale locale = portuguese,
    Catalog? catalog,
    bool noCatalog = false,
    Future<Set<int>> Function()? forms,
  }) async {
    await pumpWidgetApp(
      tester,
      page,
      size: size,
      locale: locale,
      overrides: [
        _withCatalog(noCatalog ? null : catalog ?? _catalog),
        fakeBackendProvider.overrideWithValue(
          FakeBackend.fromCatalog(_catalog),
        ),
        ownedFormsProvider.overrideWith(
          (ref) => forms == null ? Future.value(owned) : forms(),
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) =>
      tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  for (final size in [compactSize, expandedSize]) {
    testWidgets('Nacional: progresso, registradas e as que faltam '
        '(${size.width.toInt()}px)', (tester) async {
      await pump(tester, size: size);
      expect(find.text('9 espécies'), findsOneWidget);
      expect(find.text('2 registradas (22%) · faltam 7'), findsOneWidget);
      expect(find.text('Bulbasaur'), findsOneWidget);
      await scrollTo(tester, find.text('Nihilego'));
      expect(find.text('#0793'), findsOneWidget);
    });
  }

  testWidgets('filtros: situação, tipo e busca', (tester) async {
    await pump(tester, size: const Size(600, 2000));
    await tester.tap(find.text('Faltando'));
    await tester.pumpAndSettle();
    expect(find.text('Bulbasaur'), findsNothing);
    expect(find.text('Ivysaur'), findsOneWidget);
    await tester.tap(find.text('Registradas'));
    await tester.pumpAndSettle();
    expect(find.text('Ivysaur'), findsNothing);
    expect(find.text('Vaporeon'), findsOneWidget);
    await tester.tap(find.text('Todas'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pokedex-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planta').last);
    await tester.pumpAndSettle();
    expect(find.text('Bulbasaur'), findsOneWidget);
    expect(find.text('Ivysaur'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pokedex-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qualquer tipo').last);
    await tester.pumpAndSettle();
    expect(find.text('Ivysaur'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'eev');
    await tester.pumpAndSettle();
    expect(find.text('Eevee'), findsOneWidget);
    expect(find.text('Bulbasaur'), findsNothing);
    await tester.enterText(find.byType(TextField), '#134');
    await tester.pumpAndSettle();
    expect(find.text('Vaporeon'), findsOneWidget);
    expect(find.text('Eevee'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma espécie com esses filtros.'), findsOneWidget);
  });

  testWidgets('Gerações: a primeira, e troca pelo menu', (tester) async {
    await pump(tester, size: const Size(600, 2000));
    await tester.tap(find.text('Gerações'));
    await tester.pumpAndSettle();
    expect(find.text('6 espécies'), findsOneWidget);
    expect(find.text('Espeon'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pokedex-generation')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Geração II').last);
    await tester.pumpAndSettle();
    expect(find.text('3 espécies'), findsOneWidget);
    expect(find.text('Espeon'), findsOneWidget);
    expect(find.text('Bulbasaur'), findsNothing);
  });

  testWidgets('Jogos: as pokédex do jogo, com o número regional', (
    tester,
  ) async {
    await pump(tester, size: const Size(600, 2000));
    await tester.tap(find.text('Jogos'));
    await tester.pumpAndSettle();
    // O mais recente: Scarlet/Violet, com Paldea e Kitakami (DLC).
    expect(find.text('Paldea'), findsOneWidget);
    expect(find.text('Kitakami'), findsOneWidget);
    expect(find.text('DLC'), findsOneWidget);
    expect(find.text('#001 · #0133'), findsOneWidget);
    // Só as registradas: o título passa para a primeira que sobra.
    await tester.tap(find.text('Registradas'));
    await tester.pumpAndSettle();
    expect(find.text('Paldea'), findsOneWidget);
    expect(find.text('Vaporeon'), findsOneWidget);
    expect(find.text('Kitakami'), findsNothing);
    await tester.tap(find.text('Todas'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pokedex-game')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Sword').last);
    await tester.pumpAndSettle();
    expect(find.text('Galar'), findsOneWidget);
    expect(find.text('Aventura Dinamax'), findsOneWidget);
    // Lista extra, sem número regional: só o nacional.
    expect(find.text('#0150'), findsOneWidget);
  });

  testWidgets('sem catálogo, avisa', (tester) async {
    await pump(tester, noCatalog: true);
    expect(
      find.text('A Pokédex precisa do catálogo, que não foi carregado.'),
      findsOneWidget,
    );
  });

  testWidgets('erro ao ler os espécimes, com retry', (tester) async {
    var calls = 0;
    await pump(
      tester,
      forms: () async {
        if (calls++ == 0) throw const DataFailure(Problem.invalidData());
        return owned;
      },
    );
    expect(find.text('Dados inválidos.'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('9 espécies'), findsOneWidget);
  });

  testWidgets('em inglês', (tester) async {
    await pump(tester, locale: english);
    expect(find.text('National'), findsOneWidget);
    expect(find.text('9 species'), findsOneWidget);
    expect(find.text('2 registered (22%) · 7 missing'), findsOneWidget);
  });

  group('ficha da espécie', () {
    for (final size in [compactSize, expandedSize]) {
      testWidgets('formas com ✓ e "Na pokédex de" (${size.width.toInt()}px)', (
        tester,
      ) async {
        await pump(
          tester,
          size: size,
          page: const PokedexSpeciesPage(species: 'vaporeon'),
        );
        expect(find.text('Vaporeon  #0134'), findsOneWidget);
        expect(find.text('Geração I'), findsOneWidget);
        expect(find.text('Registrada · 1 de 2 formas'), findsOneWidget);
        expect(find.text('Formas · 2'), findsOneWidget);
        expect(find.text('Galar'), findsWidgets);
        await scrollTo(tester, find.text('Na pokédex de'));
        expect(find.textContaining('Paldea'), findsWidgets);
      });
    }

    testWidgets('não registrada, sem pokédex; abre a ficha completa', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(600, 2000),
        page: const PokedexSpeciesPage(species: 'venusaur'),
      );
      expect(find.text('Ainda não registrada'), findsOneWidget);
      expect(
        find.text('Não está na pokédex de nenhum jogo do catálogo.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Dados, golpes e evoluções'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pokedex-form-10033')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('espécie desconhecida', (tester) async {
      await pump(tester, page: const PokedexSpeciesPage(species: 'missingno'));
      expect(find.text('Espécie não encontrada no catálogo.'), findsOneWidget);
    });

    testWidgets('erro ao ler os espécimes, com retry', (tester) async {
      var calls = 0;
      await pump(
        tester,
        page: const PokedexSpeciesPage(species: 'eevee'),
        forms: () async {
          if (calls++ == 0) throw const DataFailure(Problem.invalidData());
          return owned;
        },
      );
      expect(find.text('Dados inválidos.'), findsOneWidget);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.text('Ainda não registrada'), findsOneWidget);
    });
  });

  testWidgets('no app: a aba abre a lista, e a linha abre a ficha', (
    tester,
  ) async {
    await pumpFullApp(
      tester,
      size: compactSize,
      backend: FakeBackend.fromCatalog(_catalog),
      overrides: [_withCatalog(_catalog)],
    );
    await tester.tap(find.text('Pokédex'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bulbasaur'));
    await tester.pumpAndSettle();
    expect(find.text('Bulbasaur  #0001'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('9 espécies'), findsOneWidget);
  });
}
