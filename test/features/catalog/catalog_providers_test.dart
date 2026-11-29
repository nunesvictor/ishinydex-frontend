import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/core/utils/origin_mark.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/catalog/data/catalog_loader.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/local/data/local_data_storage.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fixtures/catalog_fixture.dart';
import '../../helpers/helpers.dart';

const _url = 'https://pages.example/ishinydex/catalog/catalog.json';
const _demo = Env(catalogUrl: _url);

void main() {
  late Dio dio;
  late DioAdapter adapter;

  setUp(() {
    dio = Dio();
    adapter = DioAdapter(dio: dio);
  });

  test('bootDio: com tempo limite, para o boot não ficar pendurado', () {
    final options = bootDio().options;
    expect(options.connectTimeout, bootTimeout);
    expect(options.receiveTimeout, bootTimeout);
  });

  test('demonstração sem CATALOG_URL: nada muda', () async {
    expect(await catalogOverrides(const Env(), dio), isEmpty);
    expect(createContainer().read(catalogLoadProvider), isNull);
  });

  test('carrega o catálogo e a demonstração passa a usá-lo', () async {
    adapter.onGet(_url, (server) => server.reply(200, catalogJson()));

    final overrides = await catalogOverrides(
      _demo,
      dio,
      latency: Duration.zero,
    );
    final container = createContainer(overrides: overrides);

    final load = container.read(catalogLoadProvider)!;
    expect(load.catalog.version, 'catalog-2026.10.03');
    expect(load.elapsed, isA<Duration>());
    final backend = container.read(fakeBackendProvider);
    expect(backend.catalog, same(load.catalog));
    expect((await backend.fetchForm(150)).genderRate, -1);
  });

  test('catálogo indisponível: segue com o seed fixo', () async {
    adapter.onGet(_url, (server) => server.reply(404, null));

    expect(await catalogOverrides(_demo, dio), isEmpty);
  });

  group('modo local', () {
    const local = Env(localData: true);

    test('sem armazenamento informado, usa o shared_preferences', () async {
      SharedPreferences.setMockInitialValues({});
      adapter.onGet(_url, (server) => server.reply(200, catalogJson()));
      final overrides = await catalogOverrides(
        const Env(localData: true, catalogUrl: _url),
        dio,
      );
      expect(overrides, hasLength(3));
    });

    test('catálogo embarcado (#440): dos assets, sem rede', () async {
      SharedPreferences.setMockInitialValues({});
      final keys = <String>[];
      var removed = 0;
      final overrides = await catalogOverrides(
        // O CATALOG_URL fica de lado: o adaptador não responde a ele.
        const Env(localData: true, embeddedCatalog: true, catalogUrl: _url),
        dio,
        assetText: (key) async {
          keys.add(key);
          return jsonEncode(catalogJson());
        },
        removeLegacyCache: () async => removed++,
      );
      expect(overrides, hasLength(3));
      expect(keys, ['assets/catalog/catalog.json']);
      // O catálogo que a v2.27 guardava em disco é apagado.
      expect(removed, 1);
    });

    test('demonstração com catálogo embarcado: também dos assets', () async {
      final overrides = await catalogOverrides(
        const Env(embeddedCatalog: true),
        dio,
        latency: Duration.zero,
        assetText: (_) async => jsonEncode(catalogJson()),
      );
      final container = createContainer(overrides: overrides);
      expect(
        container.read(catalogLoadProvider)?.catalog.version,
        'catalog-2026.10.03',
      );
    });

    test('o assetTextProvider lê do bundle do app', () {
      expect(createContainer().read(assetTextProvider), same(bundleText));
    });

    test('sem CATALOG_URL não abre', () {
      expect(() => catalogOverrides(local, dio), throwsA(isA<StateError>()));
    });

    testWidgets('carrega os dados salvos e grava depois de cada uso', (
      tester,
    ) async {
      adapter.onGet(_url, (server) => server.reply(200, catalogJson()));
      final storage = InMemoryLocalDataStorage();
      final overrides = await tester.runAsync(
        () => localOverrides(
          local,
          downloadText(dio, _url),
          storage,
          saveDelay: const Duration(milliseconds: 10),
        ),
      );
      final container = createContainer(overrides: overrides!);
      final backend = container.read(fakeBackendProvider);
      expect(backend.randomIds, true);
      expect(container.read(catalogLoadProvider), isNotNull);

      await tester.runAsync(() async {
        await backend.createTrainer(name: 'Ash', trainerId: '123456');
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(storage.data, contains('"trainerId":"123456"'));

      // Reabrir: os dados voltam.
      final reopened = await tester.runAsync(
        () => catalogOverrides(
          const Env(localData: true, catalogUrl: _url),
          dio,
          storage: storage,
        ),
      );
      final again = createContainer(overrides: reopened!);
      final trainers = await tester.runAsync(
        () => again.read(fakeBackendProvider).fetchTrainers(),
      );
      expect(trainers!.single.trainerId, '123456');
    });
  });

  group('FakeBackend.fromCatalog', () {
    late FakeBackend backend;

    setUp(() {
      backend = FakeBackend.fromCatalog(
        Catalog.fromJson(catalogJson(), spriteBase: Env.defaultSpritesBaseUrl),
      );
    });

    test('formas, opções, versões e shiny locks do catálogo', () async {
      final detail = await backend.fetchForm(1);
      expect(detail.stats.first, const FormStat(stat: 'hp', baseStat: 45));
      expect(detail.debutVersions, ['red', 'blue']);
      expect((await backend.fetchForm(150)).isDistroOnly, true);
      expect((await backend.fetchOptions()).nature.first.value, 'modest');
      expect(
        [for (final v in (await backend.fetchVersions()).take(2)) v.name],
        [goVersion, 'red'],
      );
      expect(
        (await backend.fetchShinyLocks()).single.caption,
        'Mewtwo de evento',
      );
      expect((await backend.searchForms('196')).single.name, 'espeon');
      // A Mega compartilha o nº nacional.
      expect(
        [for (final f in await backend.searchForms('3')) f.name],
        ['venusaur', 'venusaur-mega'],
      );
    });

    test('os dex de exemplo não saem desatualizados (#335)', () async {
      final dexes = await backend.fetchDexes();
      for (final dex in dexes) {
        expect(await backend.previewDexUpdate(dex.id), isNull);
      }
      // O Living Dex pelo atalho, com a receita guardada.
      expect(dexes.last.recipe?.preset, DexPreset.living);
    });

    test('dex padrão inteiro no shiny dex, mais um living dex', () async {
      final dexes = await backend.fetchDexes();
      expect(dexes.map((d) => d.name), ['Shiny Living Dex', 'Living Dex']);
      final slots = await backend.fetchSlots(
        dexId: dexes.first.id,
        boxId: (await backend.fetchBoxes(dexes.first.id)).first.id,
      );
      expect([
        for (final s in slots) s.form?.id,
      ], containsAllInOrder([1, 2, 3, 133, 134, 196, 150, 172, 793]));
    });

    test('marca de origem e pokébola vêm do catálogo', () async {
      final trainer = (await backend.fetchTrainers()).firstWhere(
        (t) => t.version == 'scarlet',
      );
      final specimen = await backend.create(
        SpecimenDraft(form: 2, ot: trainer.id, pokeball: 'poke-ball'),
      );
      expect(specimen.originMark, 'paldea');
      expect(
        specimen.pokeballSpriteUrl,
        '${Env.defaultSpritesBaseUrl}/items/poke-ball.png',
      );
    });
  });
}
