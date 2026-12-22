import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/utils/origin_mark.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';

import '../fixtures/catalog_fixture.dart';

// As Pokébolas por jogo de origem (#439). Na fixture: Scarlet/Violet
// (Paldea), o GO e os dois jogos da marca do Game Boy; X/Y fica sem regra.

Catalog _catalog({bool balls = true}) => Catalog.fromJson({
  ...catalogJson(),
  if (balls)
    'originBalls': [
      {
        'versionGroup': 'scarlet-violet',
        'capture': ['poke-ball'],
        'egg': ['moon-ball'],
        'gift': ['cherish-ball'],
        'doubt': <String>[],
      },
      // Um grupo só com captura (as outras chaves faltando).
      {
        'versionGroup': 'pokemon-go',
        'capture': ['poke-ball', 'great-ball'],
      },
      {
        'versionGroup': 'red-blue',
        'capture': ['poke-ball'],
      },
      {
        'versionGroup': 'gold-silver',
        'capture': ['great-ball'],
        'egg': ['poke-ball'],
        'doubt': ['cherish-ball'],
      },
    ],
}, spriteBase: Env.defaultSpritesBaseUrl);

void main() {
  group('Catalog.originBalls', () {
    final catalog = _catalog();

    test('pelo jogo do OT, com o caminho de cada bola', () {
      expect(catalog.hasOriginBalls, isTrue);
      expect(catalog.originBalls(version: 'scarlet'), {
        'poke-ball': BallPath.capture,
        'moon-ball': BallPath.egg,
        'cherish-ball': BallPath.gift,
      });
      // O GO Park (marca do GO) vale o GO, qualquer que seja o jogo.
      expect(
        catalog.originBalls(version: 'scarlet', mark: OriginMark.go.slug),
        {'poke-ball': BallPath.capture, 'great-ball': BallPath.capture},
      );
    });

    test('sem OT, todos os jogos da marca, pelo caminho mais direto', () {
      expect(catalog.originBalls(mark: 'game-boy'), {
        'poke-ball': BallPath.capture,
        'great-ball': BallPath.capture,
        'cherish-ball': BallPath.doubt,
      });
      expect(catalog.originBalls(mark: 'paldea'), hasLength(3));
    });

    test('sem regra: jogo ou marca sem dados, nada, catálogo antigo', () {
      expect(catalog.originBalls(version: 'x'), isNull);
      expect(catalog.originBalls(mark: 'kalos'), isNull);
      expect(catalog.originBalls(mark: 'desconhecida'), isNull);
      expect(catalog.originBalls(), isNull);
      final old = _catalog(balls: false);
      expect(old.hasOriginBalls, isFalse);
      expect(old.originBalls(version: 'scarlet'), isNull);
    });
  });

  group('backend local', () {
    late FakeBackend backend;
    late int scarlet;
    late int noGame;

    setUp(() async {
      backend = FakeBackend.local(_catalog());
      scarlet = (await backend.createTrainer(
        name: 'Ash',
        trainerId: '1',
        version: 'scarlet',
      )).id;
      noGame = (await backend.createTrainer(name: 'Ash', trainerId: '2')).id;
    });

    Future<Specimen> create({int? ot, String? ball, String? mark}) =>
        backend.create(
          SpecimenDraft(
            form: 1,
            ability: '',
            ot: ot,
            pokeball: ball,
            markChoice: mark,
          ),
        );

    final impossible = throwsA(
      isA<ValidationFailure>().having(
        (f) => f.errorsFor('pokeball'),
        'pokeball',
        [const Problem.impossibleBall(1)],
      ),
    );

    test('cadastrar: só as bolas do jogo do OT ou da marca', () async {
      expect(create(ot: scarlet, ball: 'great-ball'), impossible);
      expect(
        create(ot: noGame, ball: 'great-ball', mark: 'paldea'),
        impossible,
      );
      expect(
        (await create(ot: scarlet, ball: 'moon-ball')).pokeball,
        'moon-ball',
      );
      // Sem jogo nem marca, ou sem bola: sem regra.
      expect(
        (await create(ot: noGame, ball: 'great-ball')).pokeball,
        'great-ball',
      );
      expect((await create(ot: scarlet)).pokeball, isNull);
    });

    test('um valor de antes vira impossível: filtro, aviso e editar', () async {
      final old = await create(ot: noGame, ball: 'great-ball');
      final ok = await create(ot: scarlet, ball: 'poke-ball');
      // Trocar o OT no lote não confere a bola: o valor fica impossível.
      await backend.bulkUpdate(
        ids: [old.id],
        changes: SpecimenChanges(ot: SetTo(scarlet)),
      );
      final stored = await backend.fetchSpecimen(old.id);
      expect(backend.ballAllowed(stored), isFalse);
      expect(backend.ballAllowed(ok), isTrue);
      expect(
        await backend.fetchSpecimenIds(
          const SpecimenQuery(impossibleBall: true),
        ),
        [old.id],
      );
      // Editar segura o salvar até trocar a bola ou o OT.
      expect(
        backend.update(old.id, SpecimenDraft.fromSpecimen(stored)),
        impossible,
      );
      final fixed = await backend.update(
        old.id,
        SpecimenDraft.fromSpecimen(stored).copyWith(pokeball: 'poke-ball'),
      );
      expect(backend.ballAllowed(fixed), isTrue);
    });

    test('lote: bola impossível para algum, nada muda', () async {
      final a = await create(ot: scarlet, ball: 'poke-ball');
      final b = await create(ot: noGame, ball: 'poke-ball');
      final c = await create(ot: scarlet, ball: 'poke-ball');
      await expectLater(
        backend.bulkUpdate(
          ids: [c.id, b.id, a.id],
          changes: const SpecimenChanges(pokeball: SetTo('great-ball')),
        ),
        throwsA(
          isA<BallConflictFailure>()
              .having(
                (f) => [for (final x in f.conflicts) x.id],
                'ids',
                [a.id, c.id]..sort(),
              )
              .having((f) => f.errorsFor('pokeball'), 'problem', [
                const Problem.impossibleBall(2),
              ]),
        ),
      );
      expect((await backend.fetchSpecimen(b.id)).pokeball, 'poke-ball');
      // Sem os do conflito, aplica; tirar a bola não é conferido.
      expect(
        await backend.bulkUpdate(
          ids: [b.id],
          changes: const SpecimenChanges(pokeball: SetTo('great-ball')),
        ),
        1,
      );
      expect(
        await backend.bulkUpdate(
          ids: [a.id],
          changes: const SpecimenChanges(pokeball: SetTo(null)),
        ),
        1,
      );
    });
  });

  test('providers: com o catálogo, a regra; sem, livre', () {
    final backend = FakeBackend.local(_catalog());
    final container = ProviderContainer(
      overrides: [fakeBackendProvider.overrideWithValue(backend)],
    );
    addTearDown(container.dispose);
    expect(
      container.read(originBallsProvider)(version: 'scarlet'),
      contains('moon-ball'),
    );
    expect(
      container.read(ballAllowedProvider)(
        const Specimen(
          id: 1,
          form: 1,
          originVersion: 'scarlet',
          pokeball: 'great-ball',
        ),
      ),
      isFalse,
    );
    final seeded = ProviderContainer(
      overrides: [fakeBackendProvider.overrideWithValue(FakeBackend())],
    );
    addTearDown(seeded.dispose);
    expect(seeded.read(originBallsProvider)(version: 'scarlet'), isNull);
  });

  test('SpecimenQuery: o filtro de Pokébola impossível', () {
    const query = SpecimenQuery(impossibleBall: true);
    expect(query.advancedCount, 1);
    expect(query.toQueryParameters(), {'impossible_ball': true});
    expect(query.clearAdvanced().impossibleBall, isFalse);
  });
}
