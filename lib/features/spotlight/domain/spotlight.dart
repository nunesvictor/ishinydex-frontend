/// A busca do iPhone (Spotlight, #501): as formas do catálogo entram no
/// índice do iOS, com o nome, o número e como estão para a pessoa (caçada
/// aberta, tem o shiny ou falta). O toque abre o app pelo mesmo caminho das
/// ações rápidas (`form:<id>`, ver `OpenForm`).
library;

import 'package:flutter/foundation.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:ishinydex/l10n/app_localizations.dart';

/// Um resultado da busca: uma forma.
@immutable
class SpotlightEntry {
  const SpotlightEntry({
    required this.formId,
    required this.title,
    required this.subtitle,
    required this.keywords,
  });

  final int formId;

  /// "Eevee", ou "Eevee (Gmax)" numa forma alternativa.
  final String title;

  /// "#0133 · Caçada aberta: 842 encontros".
  final String subtitle;

  /// O que mais acha a forma: o nome da espécie e o número, com e sem os
  /// zeros ("0133" e "133").
  final List<String> keywords;

  /// O que o lado nativo recebe; o `id` é o que volta no toque.
  Map<String, Object?> toJson() => {
    'id': 'form:$formId',
    'title': title,
    'subtitle': subtitle,
    'keywords': keywords,
  };
}

/// Todas as formas de [catalog], na ordem da Pokédex. [owned] são as formas
/// com espécime (o "Tenho o shiny"); das [hunts], vale a ativa (não pausada)
/// de cada forma, a primeira da lista.
List<SpotlightEntry> spotlightEntries({
  required Catalog catalog,
  required Set<int> owned,
  required List<ShinyHunt> hunts,
  required AppLocalizations l10n,
}) {
  final open = <int, ShinyHunt>{};
  for (final hunt in hunts) {
    if (!hunt.paused) open.putIfAbsent(hunt.form, () => hunt);
  }
  return [
    for (final species in catalog.pokedexSpecies)
      for (final formId in species.forms)
        if (catalog.formRef(formId) case final form)
          SpotlightEntry(
            formId: formId,
            title: form.formName.isEmpty
                ? species.displayName
                : '${species.displayName} (${prettifyName(form.formName)})',
            subtitle: [
              if (species.dexNumber.isNotEmpty) species.dexNumber,
              switch (open[formId]) {
                final hunt? => l10n.spotlightHuntOpen(
                  l10n.huntCount(hunt.count, hunt.unit),
                ),
                null when owned.contains(formId) => l10n.spotlightOwned,
                null => l10n.spotlightMissing,
              },
            ].join(' · '),
            keywords: [
              species.displayName,
              if (species.nationalNumber case final n?) ...[
                '$n'.padLeft(4, '0'),
                '$n',
              ],
            ],
          ),
  ];
}
