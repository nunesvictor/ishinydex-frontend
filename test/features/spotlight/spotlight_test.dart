import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/catalog/data/catalog_loader.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/form_info_tabs.dart';
import 'package:ishinydex/features/pokedex/presentation/pokedex_species_page.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_focus_page.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:ishinydex/features/shortcuts/shortcuts_providers.dart';
import 'package:ishinydex/features/spotlight/data/spotlight_index.dart';
import 'package:ishinydex/features/spotlight/domain/spotlight.dart';
import 'package:ishinydex/features/spotlight/presentation/spotlight_lifecycle.dart';
import 'package:ishinydex/features/spotlight/spotlight_providers.dart';
import 'package:ishinydex/l10n/app_localizations_en.dart';
import 'package:ishinydex/l10n/app_localizations_pt.dart';

import '../../fixtures/catalog_fixture.dart';
import '../../helpers/helpers.dart';
import '../shortcuts/fake_native_shortcuts.dart';

/// Guarda o que iria para o índice.
class _FakeIndex implements SpotlightIndex {
  final sent = <List<SpotlightEntry>>[];

  @override
  bool get available => true;

  @override
  Future<void> replace(List<SpotlightEntry> entries) async => sent.add(entries);
}

void main() {
  final catalog = Catalog.fromJson(catalogJson(), spriteBase: 'http://s');

  group('as linhas do índice (#501)', () {
    test('todas as formas, com o número e como estão', () {
      final entries = spotlightEntries(
        catalog: catalog,
        owned: {134},
        hunts: const [
          ShinyHunt(id: 1, form: 133, count: 842),
          // A pausada não conta; a segunda da mesma forma, também não.
          ShinyHunt(id: 2, form: 196, count: 5, paused: true),
          ShinyHunt(id: 3, form: 133, count: 1),
          ShinyHunt(id: 4, form: 150, count: 90, unit: 'hours'),
        ],
        l10n: AppLocalizationsPt(),
      );
      expect(entries, hasLength(12));
      final byId = {for (final e in entries) e.formId: e};
      expect(byId[133]!.title, 'Eevee');
      expect(byId[133]!.subtitle, '#0133 · Caçada aberta: 842 encontros');
      expect(byId[134]!.subtitle, '#0134 · Tenho o shiny');
      expect(byId[196]!.subtitle, '#0196 · Falta na PersonalDex');
      expect(byId[150]!.subtitle, '#0150 · Caçada aberta: 1 h 30 min');
      expect(byId[10600]!.title, 'Vaporeon (Galar)');
      expect(byId[10600]!.keywords, ['Vaporeon', '0134', '134']);
      expect(byId[133]!.toJson(), {
        'id': 'form:133',
        'title': 'Eevee',
        'subtitle': '#0133 · Caçada aberta: 842 encontros',
        'keywords': ['Eevee', '0133', '133'],
      });
    });

    test('em inglês', () {
      final entries = spotlightEntries(
        catalog: catalog,
        owned: {1},
        hunts: const [ShinyHunt(id: 1, form: 2, count: 3)],
        l10n: AppLocalizationsEn(),
      );
      expect(entries.take(3).map((e) => e.subtitle), [
        '#0001 · I have the shiny',
        '#0002 · Hunt open: 3 encounters',
        '#0003 · Missing from the PersonalDex',
      ]);
    });
  });

  group('o canal', () {
    test('manda a lista; só o app do iPhone tem', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('ishinydex/spotlight');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      const entry = SpotlightEntry(
        formId: 1,
        title: 'Bulbasaur',
        subtitle: '#0001',
        keywords: ['Bulbasaur'],
      );
      const index = ChannelSpotlightIndex();
      expect(index.available, isTrue);
      await index.replace(const [entry]);
      expect(calls.single.method, 'replace');
      expect(calls.single.arguments, [entry.toJson()]);

      const none = NoSpotlightIndex();
      expect(none.available, isFalse);
      await none.replace(const [entry]);
      expect(
        spotlightIndexFor(web: false, platform: TargetPlatform.iOS),
        isA<ChannelSpotlightIndex>(),
      );
      expect(
        spotlightIndexFor(web: true, platform: TargetPlatform.iOS),
        isA<NoSpotlightIndex>(),
      );
      expect(
        spotlightIndexFor(web: false, platform: TargetPlatform.android),
        isA<NoSpotlightIndex>(),
      );
      expect(
        createContainer().read(spotlightIndexProvider),
        isA<NoSpotlightIndex>(),
      );
    });

    test('o toque volta como form:<id>', () {
      expect(ShortcutLaunch.parse('form:133'), const OpenForm(133));
      expect(ShortcutLaunch.parse('form:x'), isNull);
      expect(const OpenForm(1), isNot(const OpenForm(2)));
      expect(const OpenForm(1).hashCode, 1);
    });
  });

  group('no app', () {
    late FakeBackend backend;
    late _FakeIndex index;
    late FakeNativeShortcuts native;

    setUp(() {
      // Um aparelho novo: sem espécimes, tudo falta.
      backend = FakeBackend.local(catalog);
      index = _FakeIndex();
      native = FakeNativeShortcuts();
    });

    Future<void> pump(
      WidgetTester tester, {
      SpotlightIndex? spotlight,
      bool withCatalog = true,
      Size size = compactSize,
    }) => pumpFullApp(
      tester,
      size: size,
      backend: backend,
      overrides: [
        spotlightIndexProvider.overrideWithValue(spotlight ?? index),
        nativeShortcutsProvider.overrideWithValue(native),
        if (withCatalog)
          catalogLoadProvider.overrideWithValue(
            CatalogLoad(catalog: catalog, elapsed: Duration.zero),
          ),
      ],
    );

    testWidgets('o índice vai uma vez e de novo quando algo muda', (
      tester,
    ) async {
      await pump(tester);
      expect(index.sent, hasLength(1));
      expect(index.sent.single, hasLength(12));
      expect(
        index.sent.single.firstWhere((e) => e.formId == 793).subtitle,
        '#0793 · Falta na PersonalDex',
      );

      // Uma caçada nova muda a linha do Nihilego.
      await backend.saveShinyHunt(const ShinyHunt(id: 0, form: 793, count: 7));
      ProviderScope.containerOf(tester.element(find.byType(SpotlightLifecycle)))
          .invalidate(shinyHuntsProvider);
      await tester.pumpAndSettle();
      expect(index.sent, hasLength(2));
      expect(
        index.sent.last.firstWhere((e) => e.formId == 793).subtitle,
        '#0793 · Caçada aberta: 7 encontros',
      );
    });

    testWidgets('sem catálogo, ou fora do iPhone: nada', (tester) async {
      await pump(tester, withCatalog: false);
      expect(index.sent, isEmpty);
    });

    for (final size in [compactSize, expandedSize]) {
      testWidgets('o toque: a forma no Pokédex, com a ficha por cima ($size)', (
        tester,
      ) async {
        native.launch = const OpenForm(10600);
        await pump(tester, size: size);
        expect(find.byType(PokedexSpeciesPage), findsOne);
        final tabs = tester.widget<FormInfoTabs>(find.byType(FormInfoTabs));
        expect(tabs.formId, 10600);
      });
    }

    testWidgets('o toque com caçada ativa: o modo foco', (tester) async {
      final hunt = await backend.saveShinyHunt(
        const ShinyHunt(id: 0, form: 133),
      );
      native.launch = const OpenForm(133);
      await pump(tester);
      expect(
        tester.widget<HuntFocusPage>(find.byType(HuntFocusPage)).huntId,
        hunt.id,
      );
    });

    testWidgets('uma forma que saiu do catálogo: nada abre', (tester) async {
      native.launch = const OpenForm(999999);
      await pump(tester);
      expect(find.byType(PokedexSpeciesPage), findsNothing);
      expect(find.byType(HuntFocusPage), findsNothing);
    });
  });
}
