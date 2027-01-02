import 'package:ishinydex/core/config/env.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';

import '../../fixtures/catalog_fixture.dart';

/// O catálogo dos testes com os métodos de caça (#476): o Eevee (133) no
/// Scarlet/Violet e no Sword/Shield; o Vaporeon (134) só no Sword.
Map<String, dynamic> huntCatalogJson({bool withFile = true}) => {
  ...catalogJson(),
  'shinyMethods': [
    {
      'id': 'random',
      'label': 'Random encounters',
      'labels': {'pt-BR': 'Encontro aleatório'},
      'units': ['encounters'],
      'versions': ['scarlet', 'violet', 'sword', 'shield'],
    },
    {
      'id': 'soft-reset',
      'label': 'Soft reset',
      'units': ['resets', 'hours'],
      'versions': ['scarlet', 'violet', 'sword', 'shield'],
    },
    {
      'id': 'sos',
      'label': 'SOS Chain',
      'units': ['encounters'],
      'versions': ['scarlet', 'violet', 'sword', 'shield'],
    },
    {
      'id': 'eggs',
      'label': 'Eggs',
      'units': ['eggs'],
      'versions': ['scarlet', 'violet', 'sword', 'shield'],
    },
    {
      'id': 'masuda',
      'label': 'Masuda',
      'units': ['eggs'],
      'versions': ['scarlet', 'violet', 'sword', 'shield'],
    },
  ],
  'shinyOdds': [
    {
      'method': 'random',
      'versions': ['scarlet', 'violet', 'sword', 'shield'],
      'kind': 'rolls',
      'base': 4096,
      'rolls': 1,
      'charm': 2,
    },
    {
      'method': 'masuda',
      'versions': ['scarlet', 'violet'],
      'kind': 'rolls',
      'base': 4096,
      'rolls': 6,
    },
  ],
  'huntMethods': {
    '133': {
      'scarlet': ['random', 'eggs', 'masuda'],
      'violet': ['random', 'eggs', 'masuda'],
      'sword': ['random', 'soft-reset'],
      'shield': ['random'],
    },
    '134': {
      'sword': ['random'],
    },
    'x': {'scarlet': <String>[]},
  },
  if (withFile) 'encountersFile': 'encounters-2026.10.03.json',
};

Catalog huntCatalog({bool withFile = true}) => Catalog.fromJson(
  huntCatalogJson(withFile: withFile),
  spriteBase: Env.defaultSpritesBaseUrl,
);

/// O arquivo dos encontros dos testes.
Map<String, dynamic> encountersJson() => {
  'schemaVersion': 1,
  'version': 'catalog-2026.10.03',
  'places': ['Route 1', 'Route 2', 'Lake', 'Cave', 'Tower'],
  'methods': [
    {
      'id': 'walk',
      'labels': {'en': 'Walking', 'pt-BR': 'Andando'},
      'hunt': ['random'],
    },
    {
      'id': 'gift',
      'labels': <String, String>{},
      'hunt': ['soft-reset'],
    },
    {'id': 'malformed'},
  ],
  'conditions': <String>[],
  'encounters': {
    '133': {
      'scarlet': [
        [0, 0, 5, 10, 20, <int>[]],
        [1, 0, 5, 10, 20, <int>[]],
        [2, 0, null, null, 0, <int>[]],
        [3, 0, 1, 2, 5, <int>[]],
        [0, 0, 5, 10, 20, <int>[]],
        ['x'],
      ],
      'sword': [
        [4, 1, 5, 5, 100, <int>[]],
      ],
    },
    'x': <String, Object>{},
  },
  'notes': <String, Object>{},
};
