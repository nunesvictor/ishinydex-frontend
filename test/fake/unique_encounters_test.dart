import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/local/data/local_store.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';

import '../fixtures/catalog_fixture.dart';

// Encontro único por save (#458). Na fixture, o Eevee (133) faz o papel do
// Tornadus: encontro único em Sword (e não em Shield).

Catalog _catalog({bool unique = true}) => Catalog.fromJson({
  ...catalogJson(),
  if (unique)
    'uniqueEncounters': [
      {
        'version': 'sword',
        'forms': [133],
      },
    ],
}, spriteBase: Env.defaultSpritesBaseUrl);

void main() {
  test('o catálogo diz onde a forma é de encontro único', () {
    final catalog = _catalog();
    expect(catalog.isUniqueEncounter(133, 'sword'), isTrue);
    expect(catalog.isUniqueEncounter(133, 'shield'), isFalse);
    expect(catalog.isUniqueEncounter(1, 'sword'), isFalse);
    expect(catalog.isUniqueEncounter(133, null), isFalse);
    final galar = catalog
        .pokedexesOf(133)
        .firstWhere((g) => g.versionGroup == 'sword-shield');
    expect(galar.uniqueIn, ['sword']);
    // Catálogo antigo, sem a chave: nenhum.
    final old = _catalog(unique: false);
    expect(old.isUniqueEncounter(133, 'sword'), isFalse);
    expect(
      old
          .pokedexesOf(133)
          .firstWhere((g) => g.versionGroup == 'sword-shield')
          .uniqueIn,
      isEmpty,
    );
  });

  group('backend local', () {
    late FakeBackend backend;
    late int dexId;
    late int victor;
    late int nuzlocke;

    setUp(() async {
      backend = FakeBackend.fromCatalog(_catalog());
      dexId = backend.addDex(name: 'Caça', isShinyDex: true);
      backend.addBox(dexId: dexId, name: 'HOME 1', formIds: [133]);
      Future<int> save(String name) async {
        final trainer = await backend.createTrainer(
          name: name,
          trainerId: name,
          version: 'sword',
        );
        return (await backend.createSave(trainerId: trainer.id)).id;
      }

      victor = await save('Victor');
      nuzlocke = await save('Nuzlocke');
    });

    Future<Hunt> eevee() async => (await backend.fetchHunts(
      dexId,
      const HuntQuery(),
      page: 1,
      pageSize: 50,
    )).results.single;

    test('marcar e desmarcar; o jogo some só com todos gastos', () async {
      expect((await eevee()).versions, contains('sword'));
      expect((await eevee()).uniqueIn, ['sword']);

      final used = await backend.setEncounterUsed(victor, 133, used: true);
      expect(used.usedEncounters, [133]);
      // Marcar de novo não repete.
      await backend.setEncounterUsed(victor, 133, used: true);
      expect(
        (await backend.fetchSaves())
            .firstWhere((s) => s.id == victor)
            .usedEncounters,
        [133],
      );
      // O Nuzlocke ainda serve: o Sword fica, com o 1.
      expect((await eevee()).uniqueIn, ['sword']);

      await backend.setEncounterUsed(nuzlocke, 133, used: true);
      expect((await eevee()).versions, isNot(contains('sword')));
      expect((await eevee()).versions, contains('shield'));
      expect((await eevee()).uniqueIn, isEmpty);
      // O filtro Jogo também não acha mais o Sword.
      expect(
        (await backend.fetchHunts(
          dexId,
          const HuntQuery(versions: ['sword']),
          page: 1,
          pageSize: 50,
        )).results,
        isEmpty,
      );

      // Desfazer: volta.
      final undone = await backend.setEncounterUsed(nuzlocke, 133, used: false);
      expect(undone.usedEncounters, isEmpty);
      expect((await eevee()).versions, contains('sword'));
    });

    test('sem save da versão, o jogo fica', () async {
      final shield = (await eevee()).versions;
      expect(shield, contains('shield'));
      expect(
        backend.encounterSpent(133, (await backend.fetchSaves()).first),
        isFalse,
      );
    });

    test('save inexistente: NotFoundFailure', () {
      expect(
        backend.setEncounterUsed(999, 133, used: true),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('o espécime no save leva a cópia nova do save', () async {
      final id = backend.addSpecimen(formId: 133);
      backend.moveTo(id, victor);
      await backend.setEncounterUsed(victor, 133, used: true);
      expect((await backend.fetchSpecimen(id)).location?.usedEncounters, [133]);
    });
  });

  test(
    'registros: o campo só existe com algo marcado, e volta igual',
    () async {
      final backend = FakeBackend.local(_catalog());
      final trainer = await backend.createTrainer(
        name: 'Ash',
        trainerId: '1',
        version: 'sword',
      );
      final save = await backend.createSave(trainerId: trainer.id);
      expect(
        backend.records['saves']!.single.containsKey('usedEncounters'),
        isFalse,
      );
      await backend.setEncounterUsed(save.id, 133, used: true);
      await backend.setEncounterUsed(save.id, 1, used: true);
      final records = backend.records;
      expect(records['saves']!.single['usedEncounters'], [1, 133]);
      final loaded = FakeBackend.local(_catalog(), records: records);
      expect((await loaded.fetchSaves()).single.usedEncounters, [1, 133]);
      // O 10 é o schema que guarda o campo.
      expect(LocalStore.schemaVersion, greaterThanOrEqualTo(10));
    },
  );

  test('uniqueEncounterProvider: com o catálogo, a regra; sem, nunca', () {
    final withCatalog = ProviderContainer(
      overrides: [
        fakeBackendProvider.overrideWithValue(FakeBackend.local(_catalog())),
      ],
    );
    addTearDown(withCatalog.dispose);
    expect(withCatalog.read(uniqueEncounterProvider)(133, 'sword'), isTrue);
    final seeded = ProviderContainer(
      overrides: [fakeBackendProvider.overrideWithValue(FakeBackend())],
    );
    addTearDown(seeded.dispose);
    expect(seeded.read(uniqueEncounterProvider)(133, 'sword'), isFalse);
  });
}
