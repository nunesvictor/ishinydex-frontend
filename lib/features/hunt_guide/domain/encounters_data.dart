/// O arquivo dos encontros (`encounters-AAAA.MM.DD.json`, backend#153): onde
/// cada Pokémon aparece em cada jogo e como. Compacto: os lugares e os
/// métodos ficam em listas, e cada encontro aponta para eles pelo índice.
class EncountersData {
  const EncountersData({
    required this.places,
    required this.methods,
    required this.encounters,
  });

  factory EncountersData.fromJson(Map<String, dynamic> json) => EncountersData(
    places: [for (final p in json['places'] as List) '$p'],
    methods: [
      for (final m in json['methods'] as List)
        if (m case {'id': final String id, 'hunt': final List<Object?> hunt})
          EncounterMethod(
            id: id,
            labels: {
              for (final MapEntry(:key, :value)
                  in ((m['labels'] as Map?) ?? const {}).entries)
                '$key': '$value',
            },
            hunt: [for (final h in hunt) '$h'],
          ),
    ],
    encounters: {
      for (final MapEntry(key: pokemon, value: versions)
          in (json['encounters'] as Map).entries)
        ?int.tryParse('$pokemon'): {
          for (final MapEntry(key: version, value: rows)
              in (versions as Map).entries)
            '$version': [
              for (final row in rows as List)
                if (row case [
                  final int place,
                  final int method,
                  final int? minLevel,
                  final int? maxLevel,
                  final num chance,
                  ...,
                ])
                  (
                    place: place,
                    method: method,
                    minLevel: minLevel,
                    maxLevel: maxLevel,
                    chance: chance.toInt(),
                  ),
            ],
        },
    },
  );

  /// Os lugares, em inglês (como nos jogos em inglês).
  final List<String> places;

  /// Os métodos de encontro (andar no mato, pescar, presente...).
  final List<EncounterMethod> methods;

  /// Por id de Pokémon e versão, os encontros.
  final Map<int, Map<String, List<Encounter>>> encounters;

  /// Os lugares onde o Pokémon [pokemon] aparece no jogo [version] por um
  /// método de encontro que abre o método de caça [hunt]. Sem nenhum (os
  /// métodos que vêm por cima dos encontros, como o Poké Radar), todos os
  /// lugares do jogo. Sem repetir, na ordem do arquivo.
  List<String> placesFor(int pokemon, String version, String hunt) {
    final rows = encounters[pokemon]?[version] ?? const [];
    final direct = [
      for (final r in rows)
        if (methods[r.method].hunt.contains(hunt)) r,
    ];
    return {for (final r in direct.isEmpty ? rows : direct) places[r.place]}
        .toList();
  }

  /// Todos os lugares do Pokémon no jogo.
  List<String> allPlaces(int pokemon, String version) => {
    for (final r in encounters[pokemon]?[version] ?? const <Encounter>[])
      places[r.place],
  }.toList();
}

/// Um método de encontro e os métodos de caça que ele abre.
class EncounterMethod {
  const EncounterMethod({
    required this.id,
    required this.labels,
    required this.hunt,
  });

  final String id;
  final Map<String, String> labels;
  final List<String> hunt;
}

/// Um encontro: o lugar e o método (índices), os níveis e a chance (0 = a
/// curadoria não diz).
typedef Encounter = ({
  int place,
  int method,
  int? minLevel,
  int? maxLevel,
  int chance,
});
