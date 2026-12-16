import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';

import '../../fixtures/api_fixtures.dart';

/// Os textos em pt-BR, sem montar uma tela.
final AppLocalizations _pt = lookupAppLocalizations(const Locale('pt'));

void main() {
  test('Specimen.fromJson com dados reais', () {
    final specimen = Specimen.fromJson(specimenJson);
    expect(specimen.form, 1);
    expect(specimen.isDeposited, true);
    expect(specimen.capturedAt, DateTime(2024, 9, 23));
    expect(specimen.spriteUrl, contains('/shiny/1.png'));
    expect(specimen.displayName, 'Bulbasaur');
    expect(specimen.originVersion, 'scarlet');
    expect(specimen.originMark, 'paldea');
    expect(
      SpecimenOptions.fromJson(optionsJson).originMark.map((c) => c.value),
      ['paldea', 'go', 'none'],
    );
  });

  test('Save.fromJson, com o treinador', () {
    final save = Save.fromJson({
      'id': 1,
      'label': 'Switch',
      'trainer': {
        'id': 2,
        'name': 'Ash',
        'trainer_id': '123456',
        'version': 'scarlet',
      },
    });
    expect((save.label, save.trainer.name), ('Switch', 'Ash'));
  });

  test('Specimen.displayName', () {
    expect(const Specimen(id: 1, form: 1, nickname: 'Bu').displayName, 'Bu');
    expect(const Specimen(id: 2, form: 1).displayName, 'Specimen #2');
    expect(const Specimen(id: 2, form: 1).spriteUrl, isNull);
    expect(const Specimen(id: 2, form: 1).isDeposited, false);
  });

  test('SpecimenDraft.toRequestJson omite vazios e formata a data', () {
    expect(const SpecimenDraft(form: 3, nickname: '').toRequestJson(), {
      'form': 3,
      'is_alpha': false,
      'is_shiny': false,
    });
    expect(
      SpecimenDraft(
        form: 3,
        nickname: 'N',
        ability: 'overgrow',
        language: 'en',
        gender: 'male',
        nature: 'adamant',
        isAlpha: true,
        isShiny: true,
        markChoice: 'go',
        capturedAt: DateTime(2024, 1, 5, 13),
        pokeball: 'poke-ball',
        observation: 'obs',
        ot: 7,
      ).toRequestJson(),
      {
        'form': 3,
        'nickname': 'N',
        'ability': 'overgrow',
        'language': 'en',
        'gender': 'male',
        'nature': 'adamant',
        'is_alpha': true,
        'is_shiny': true,
        'mark_choice': 'go',
        'captured_at': '2024-01-05',
        'pokeball': 'poke-ball',
        'observation': 'obs',
        'ot': 7,
      },
    );
  });

  test('SpecimenDraft.fromSpecimen e toUpdateJson (null nos vazios)', () {
    final draft = SpecimenDraft.fromSpecimen(Specimen.fromJson(specimenJson));
    expect(draft.form, 1);
    expect(draft.ability, 'overgrow');
    expect(draft.isShiny, true);
    expect(draft.capturedAt, DateTime(2024, 9, 23));
    expect(draft.toUpdateJson(), {
      'nickname': null,
      'ability': 'overgrow',
      'language': 'en',
      'gender': 'male',
      'nature': 'naughty',
      'is_alpha': false,
      'is_shiny': true,
      'mark_choice': null,
      'captured_at': '2024-09-23',
      'pokeball': null,
      'observation': null,
      'ot': 7,
      'hunt': null,
    });
    expect(
      const SpecimenDraft(form: 1).toUpdateJson(),
      containsPair('captured_at', null),
    );
  });

  test('FormDetail, opções e treinadores', () {
    final form = FormDetail.fromJson(formDetailJson);
    expect(form.abilities.last.isHidden, true);
    expect(form.types.first.type, 'grass');
    final options = SpecimenOptions.fromJson(optionsJson);
    expect(options.pokeball.single.label, 'Poké Ball');
    expect(options.pokeball.single.spriteUrl, endsWith('/poke-ball.png'));
    expect(options.nature.single.spriteUrl, isNull);
    final trainer = Trainer.fromJson(
      (trainerPageJson['results']! as List).first as Map<String, dynamic>,
    );
    expect(trainer.label, 'Ash (123456) · Ultra Moon');
    expect(trainer.copyWith(version: null).label, 'Ash (123456)');
  });

  test('SpecimenQuery.copyWith muda só o pedido', () {
    final query = emptySpecimenQuery.copyWith(alphaOnly: true);
    expect(query.alphaOnly, true);
    expect(query.copyWith(search: 'x').alphaOnly, true);
    expect(query.copyWith(shinyOnly: true).shinyOnly, true);
  });

  test('SpecimenQuery: igualdade por valor, inclusive das listas', () {
    // Chave de provider: duas consultas iguais precisam ser a mesma chave.
    expect(
      const SpecimenQuery(pokeballs: ['dive-ball']),
      SpecimenQuery(pokeballs: ['dive-ball'].toList()),
    );
  });

  test('SpecimenQuery.toQueryParameters envia só os filtros usados', () {
    expect(emptySpecimenQuery.toQueryParameters(), isEmpty);
    expect(
      emptySpecimenQuery.copyWith(search: '  ').toQueryParameters(),
      isEmpty,
    );
    final full = SpecimenQuery(
      search: ' bulba ',
      status: SpecimenStatus.available,
      shinyOnly: true,
      alphaOnly: true,
      pokeballs: const ['dive-ball', 'dusk-ball'],
      withoutPokeball: true,
      types: const ['water', 'flying'],
      ots: const [1, 3],
      withoutOt: true,
      generations: const ['generation-i', 'generation-iv'],
      categories: const [SpeciesCategory.legendary, SpeciesCategory.mythical],
      originMarks: const ['paldea', 'none'],
      genders: const ['female'],
      natures: const ['jolly'],
      languages: const ['ja'],
      ability: ' levi ',
      capturedAfter: DateTime(2026, 1, 2),
      capturedBefore: DateTime(2026, 12, 31),
      ordering: SpecimenOrdering.capturedDesc,
    );
    expect(full.toQueryParameters(), {
      'search': 'bulba',
      'available': true,
      'is_shiny': true,
      'is_alpha': true,
      'pokeball': 'dive-ball,dusk-ball,none',
      'type': 'water,flying',
      'ot': '1,3,none',
      'generation': 'generation-i,generation-iv',
      'category': 'legendary,mythical',
      'origin_mark': 'paldea,none',
      'gender': 'female',
      'nature': 'jolly',
      'language': 'ja',
      'ability': 'levi',
      'captured_after': '2026-01-02',
      'captured_before': '2026-12-31',
      'ordering': '-captured_at',
    });
    // Só "sem": a lista vai com o valor especial sozinho.
    expect(const SpecimenQuery(withoutOt: true).toQueryParameters(), {
      'ot': 'none',
    });
    expect(full.advancedCount, 12);

    final cleared = full.clearAdvanced();
    expect(cleared.advancedCount, 0);
    expect(cleared.toQueryParameters(), {
      'search': 'bulba',
      'available': true,
      'is_shiny': true,
      'is_alpha': true,
    });
  });

  test('SpecimenQuery.hasFilters: rápidos e avançados; a ordem não conta', () {
    expect(emptySpecimenQuery.hasFilters, false);
    expect(
      const SpecimenQuery(ordering: SpecimenOrdering.capturedDesc).hasFilters,
      false,
    );
    expect(const SpecimenQuery(search: 'bulba').hasFilters, true);
    expect(
      const SpecimenQuery(status: SpecimenStatus.available).hasFilters,
      true,
    );
    expect(const SpecimenQuery(shinyOnly: true).hasFilters, true);
    expect(const SpecimenQuery(originMarks: ['paldea']).hasFilters, true);
    // "Só selecionados": vai como `id` e conta como filtro, mas não como
    // filtro avançado (não é da folha de filtros).
    const onlySelected = SpecimenQuery(ids: [7, 3]);
    expect(onlySelected.hasFilters, true);
    expect(onlySelected.advancedCount, 0);
    expect(onlySelected.toQueryParameters(), {'id': '7,3'});
  });

  test('SpecimenQuery.advancedCount conta grupos, não valores', () {
    expect(emptySpecimenQuery.advancedCount, 0);
    // Filtros rápidos não contam.
    expect(const SpecimenQuery(search: 'x', shinyOnly: true).advancedCount, 0);
    expect(
      const SpecimenQuery(
        pokeballs: ['a', 'b'],
        withoutPokeball: true,
      ).advancedCount,
      1,
    );
    expect(const SpecimenQuery(ability: '  ').advancedCount, 0);
    expect(SpecimenQuery(capturedBefore: DateTime(2026)).advancedCount, 1);
  });

  test('SpecimenOrdering → ordering da API', () {
    expect(SpecimenOrdering.values.map((o) => o.param), [
      'box',
      'national',
      '-captured_at',
      'captured_at',
      '-created_at',
      '-deposited_at',
    ]);
  });

  test('FieldEdit: igualdade por valor', () {
    expect(const Keep<String>(), const Keep<String>());
    expect(const Keep<String>().hashCode, const Keep<String>().hashCode);
    expect(const SetTo('a'), const SetTo('a'));
    expect(const SetTo('a').hashCode, const SetTo('a').hashCode);
    expect(const SetTo('a'), isNot(const SetTo('b')));
    expect(const SetTo<String>(null), isNot(const Keep<String>()));
  });

  test('SpecimenChanges.toJson envia só o que muda', () {
    expect(const SpecimenChanges().toJson(), isEmpty);
    expect(const SpecimenChanges().isEmpty, true);
    final changes = SpecimenChanges(
      pokeball: const SetTo('dive-ball'),
      ot: const SetTo(null),
      capturedAt: SetTo(DateTime(2026, 1, 2)),
      isShiny: const SetTo(false),
      gender: const SetTo('female'),
    );
    expect(changes.toJson(), {
      'pokeball': 'dive-ball',
      'ot': null,
      'gender': 'female',
      'captured_at': '2026-01-02',
      'is_shiny': false,
    });
    expect(changes.count, 5);
    expect(changes.isEmpty, false);
  });

  test('SpecimenStatus → filtro available da API', () {
    expect(SpecimenStatus.all.availableParam, isNull);
    expect(SpecimenStatus.available.availableParam, true);
    expect(SpecimenStatus.deposited.availableParam, false);
  });

  test('GameVersion.fromJson e label', () {
    final version = GameVersion.fromJson(const {
      'name': 'scarlet',
      'version_group': 'scarlet-violet',
      'generation': 'generation-ix',
    });
    expect(version.versionGroup, 'scarlet-violet');
    expect(version.label, 'Scarlet');
  });

  test('sortForDeposit prioriza a shininess do dex', () {
    const specimens = [
      Specimen(id: 3, form: 1),
      Specimen(id: 2, form: 1, isShiny: true),
      Specimen(id: 1, form: 1),
    ];
    expect(sortForDeposit(specimens, preferShiny: true).map((s) => s.id), [
      2,
      1,
      3,
    ]);
    expect(sortForDeposit(specimens, preferShiny: false).map((s) => s.id), [
      1,
      3,
      2,
    ]);
  });

  test('FormDetail: status e dados da espécie; rótulos dos status', () {
    final form = FormDetail.fromJson({
      ...formDetailJson,
      'stats': [
        {'stat': 'hp', 'base_stat': 45, 'effort': 0},
        {'stat': 'special-attack', 'base_stat': 65, 'effort': 1},
      ],
      'gender_rate': 1,
      'capture_rate': 45,
      'hatch_counter': 20,
      'height': 7,
      'weight': 69,
      'debut_versions': ['red', 'blue'],
      'evolution_chain': [
        [formRefJson],
        [formRefJson],
      ],
      'other_forms': [formRefJson],
    });
    expect(form.stats.last.effort, 1);
    expect(form.genderRate, 1);
    expect(form.evolutionChain.length, 2);
    expect(form.otherForms.single.name, 'rattata-alola');
    expect(
      [
        for (final stat in [
          'hp',
          'attack',
          'defense',
          'special-attack',
          'special-defense',
          'speed',
          'accuracy',
        ])
          _pt.stat(stat),
      ],
      [
        'HP',
        'Ataque',
        'Defesa',
        'Atq. Esp.',
        'Def. Esp.',
        'Velocidade',
        'Accuracy',
      ],
    );
  });

  test('gendersFor e speciesName (#408)', () {
    expect(gendersFor('oinkologne-female', 0), {'female'});
    expect(gendersFor('meowstic-male', 4), {'male'});
    expect(gendersFor('bulbasaur', null), {'male', 'female'});
    const detail = FormDetail(
      id: 1,
      name: 'tauros',
      pokeapiId: 128,
      spriteUrl: '',
      shinySpriteUrl: '',
      formName: 'paldea',
    );
    // Sem o sufixo da forma no nome: o nome inteiro.
    expect(detail.speciesName, 'tauros');
  });
}
