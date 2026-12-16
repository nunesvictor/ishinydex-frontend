import 'package:flutter_test/flutter_test.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';

import '../../fixtures/catalog_fixture.dart';

void main() {
  final catalog = Catalog.fromJson(catalogJson(), spriteBase: 'http://s');

  test('espécies na ordem nacional, com a forma padrão e as formas', () {
    expect(
      [for (final s in catalog.pokedexSpecies) s.name],
      [
        'bulbasaur',
        'ivysaur',
        'venusaur',
        'eevee',
        'vaporeon',
        'mewtwo',
        'pichu',
        'espeon',
        'nihilego',
      ],
    );
    final venusaur = catalog.speciesNamed('venusaur')!;
    expect(venusaur.defaultForm, 3);
    expect(venusaur.forms, [3, 10033]);
    expect(venusaur.displayName, 'Venusaur');
    expect(venusaur.dexNumber, '#0003');
    expect(venusaur.registeredIn({10033}), isTrue);
    expect(venusaur.registeredIn({1}), isFalse);
    expect(catalog.speciesNamed('missingno'), isNull);
    expect(catalog.pokedexGenerations, ['generation-i', 'generation-ii']);
    expect(catalog.formTypes(1), ['grass', 'poison']);
    expect(catalog.formTypes(999), isEmpty);
  });

  test('sem número nacional: sem o número e no fim', () {
    final json = catalogJson();
    // Duas sem número: entre elas, pelo nome.
    for (final (id, name) in [(9999, 'zz-unknown'), (9998, 'unknown')]) {
      (json['species'] as List).add({
        ...(json['species'] as List).first as Map<String, dynamic>,
        'name': name,
        'nationalNumber': null,
      });
      (json['pokemon'] as List).add({
        ...(json['pokemon'] as List).first as Map<String, dynamic>,
        'id': id,
        'name': name,
        'species': name,
      });
      (json['forms'] as List).add({
        ...(json['forms'] as List).first as Map<String, dynamic>,
        'id': id,
        'name': name,
        'pokemon': id,
      });
    }
    final other = Catalog.fromJson(json, spriteBase: 'http://s');
    expect(
      [for (final s in other.pokedexSpecies.skip(9)) s.name],
      ['unknown', 'zz-unknown'],
    );
    expect(other.pokedexSpecies.last.dexNumber, '');
  });

  test('pokédex do jogo: na ordem delas, sem repetir e sem as vazias', () {
    final sv = catalog.gameDexLists('scarlet-violet');
    expect(
      [for (final d in sv) (d.label, d.dlc)],
      [('Paldea', false), ('Kitakami', true)],
    );
    expect(
      [for (final e in sv.first.entries) (e.species.name, e.number)],
      [('eevee', 1), ('vaporeon', 2), ('espeon', 3)],
    );
    // A lista extra (sem números) fica, com número nulo.
    final swsh = catalog.gameDexLists('sword-shield');
    expect(swsh.last.entries.single.number, isNull);
  });
}
