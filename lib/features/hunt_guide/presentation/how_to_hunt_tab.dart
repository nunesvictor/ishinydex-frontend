import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/hunt_guide/domain/encounters_data.dart';
import 'package:ishinydex/features/hunt_guide/hunt_guide_providers.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/start_hunt_sheet.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Um jogo (ou as versões de um par, quando valem os mesmos métodos) no
/// guia.
typedef GuideGame = ({List<String> versions, List<String> methods});

/// "Como caçar" (#476), uma aba da ficha da forma: por jogo, os métodos que
/// valem para ela, com as odds (as do cartão da caçada) e os lugares, e um
/// "Caçar" que abre o "Começar caçada" já com o jogo e o método.
///
/// Os métodos vêm do catálogo; os lugares, do arquivo dos encontros, que só
/// é baixado aqui. O jogo de [gameHint] (ou o de um save) abre primeiro.
class HowToHuntTab extends ConsumerWidget {
  const HowToHuntTab({required this.formId, this.gameHint, super.key});

  final int formId;

  /// O jogo do espécime ou do save, que abre primeiro.
  final String? gameHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final catalog = ref.watch(fakeBackendProvider).catalog;
    final byVersion = catalog?.huntMethodsByVersion(formId) ?? const {};
    if (catalog == null || byVersion.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          context.l10n.huntGuideEmpty,
          style: theme.textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
      );
    }
    final saves = ref.watch(savesProvider).value ?? const <Save>[];
    final games = guideGames(catalog, byVersion);
    final hint = gameHint != null && byVersion.containsKey(gameHint)
        ? gameHint
        : saves
              .map((s) => s.trainer.version)
              .where(byVersion.containsKey)
              .firstOrNull;
    final first = games.indexWhere((g) => g.versions.contains(hint));
    final ordered = [
      if (first >= 0) games[first],
      for (final (i, g) in games.indexed)
        if (i != first) g,
    ];
    final encounters = ref.watch(encountersProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.l10n.huntGuideGames(games.length),
          style: theme.textTheme.bodySmall,
        ),
        if (encounters case AsyncError())
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.huntGuidePlacesError,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: () => ref.invalidate(encountersProvider),
                child: Text(context.l10n.tryAgain),
              ),
            ],
          ),
        for (final (i, game) in ordered.indexed)
          _GameTile(
            key: ValueKey('hunt-guide-${game.versions.join('-')}'),
            formId: formId,
            game: game,
            catalog: catalog,
            encounters: encounters.value,
            save: _saveFor(saves, game, hint),
            yours: first >= 0 && i == 0,
            expanded: i == 0,
          ),
      ],
    );
  }

  /// O save do jogo: o do [hint], se é dele; senão o primeiro.
  static Save? _saveFor(List<Save> saves, GuideGame game, String? hint) {
    final mine = [
      for (final s in saves)
        if (game.versions.contains(s.trainer.version)) s,
    ];
    return mine.where((s) => s.trainer.version == hint).firstOrNull ??
        mine.firstOrNull;
  }
}

/// Os jogos do guia, do mais novo ao mais antigo: as versões de um par
/// ficam juntas quando valem os mesmos métodos.
List<GuideGame> guideGames(
  Catalog catalog,
  Map<String, List<String>> byVersion,
) {
  final groups = [...catalog.versionGroupNames]
    ..sort(
      (a, b) =>
          catalog.versionGroupOrder(b).compareTo(catalog.versionGroupOrder(a)),
    );
  final games = <GuideGame>[];
  final seen = <String>{};
  for (final group in groups) {
    final bySet = <String, List<String>>{};
    for (final version in catalog.versionsOfGroup(group)) {
      final methods = byVersion[version];
      if (methods == null || !seen.add(version)) continue;
      bySet.putIfAbsent(methods.join(','), () => []).add(version);
    }
    for (final versions in bySet.values) {
      games.add((versions: versions, methods: byVersion[versions.first]!));
    }
  }
  return games;
}

class _GameTile extends StatelessWidget {
  const _GameTile({
    required this.formId,
    required this.game,
    required this.catalog,
    required this.encounters,
    required this.save,
    required this.yours,
    required this.expanded,
    super.key,
  });

  final int formId;
  final GuideGame game;
  final Catalog catalog;
  final EncountersData? encounters;
  final Save? save;

  /// O jogo do save: "O jogo do seu save", com o Shiny Charm.
  final bool yours;
  final bool expanded;

  /// A versão das odds e dos lugares: a do save, ou a primeira.
  String get _version => switch (save?.trainer.version) {
    final v? when game.versions.contains(v) => v,
    _ => game.versions.first,
  };

  ShinyMethod? _method(String id) =>
      catalog.shinyMethods.where((m) => m.id == id).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pokemon = catalog.pokemonOfForm(formId);
    final places = switch ((encounters, pokemon)) {
      (final data?, final p?) => data.allPlaces(p, _version).length,
      _ => 0,
    };
    final charm = yours && (save?.hasShinyCharm ?? false);
    final summary = [
      for (final id in game.methods)
        if (_method(id) case final m?) context.catalogText(m.label, m.labels),
      if (places > 0) context.l10n.huntGuidePlaces(places),
    ].join(' · ');
    return ExpansionTile(
      initiallyExpanded: expanded,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: Text(
        game.versions.map(versionLabel).join(' / '),
        style: theme.textTheme.titleSmall,
      ),
      subtitle: Text(
        yours
            ? [
                context.l10n.huntGuideYourSave,
                if (charm) context.l10n.huntGuideCharm,
              ].join(' · ')
            : summary,
        style: theme.textTheme.bodySmall,
      ),
      children: [
        for (final id in game.methods)
          if (_method(id) case final method?)
            _MethodRow(
              formId: formId,
              method: method,
              odds: _odds(context, id, hasCharm: charm),
              places: _places(context, id, pokemon),
              onHunt: () => unawaited(_hunt(context, id)),
            ),
      ],
    );
  }

  /// "1/4096", ou "1/1365 com o Charm" no jogo do save com o Charm.
  String? _odds(BuildContext context, String id, {required bool hasCharm}) {
    final rule = catalog.oddsRule(id, _version);
    if (rule == null) return null;
    final chance = rule.chance(form: formId, hasCharm: hasCharm);
    if (chance <= 0) return null;
    final label = oddsLabel(chance, context.l10n.localeName);
    return rule.charmApplies(formId, hasCharm: hasCharm)
        ? context.l10n.huntGuideOddsCharm(label)
        : label;
  }

  /// Onde: os ovos dizem como; os outros, os lugares do arquivo dos
  /// encontros (até três, e quantos mais).
  String? _places(BuildContext context, String id, int? pokemon) {
    if (id == 'eggs') return context.l10n.huntGuideEggs;
    if (id == 'masuda') return context.l10n.huntGuideMasuda;
    final data = encounters;
    if (data == null || pokemon == null) return null;
    final places = data.placesFor(pokemon, _version, id);
    if (places.isEmpty) return null;
    const shown = 3;
    return [
      ...places.take(shown),
      if (places.length > shown) '+${places.length - shown}',
    ].join(', ');
  }

  Future<void> _hunt(BuildContext context, String method) async {
    final container = ProviderScope.containerOf(context);
    final form = container.read(formRefOfProvider)(formId);
    if (form == null) return;
    await showHuntSheet(context, form: form, save: save?.id, method: method);
  }
}

/// Um método no guia: o nome, as odds, onde, e o "Caçar".
class _MethodRow extends StatelessWidget {
  const _MethodRow({
    required this.formId,
    required this.method,
    required this.odds,
    required this.places,
    required this.onHunt,
  });

  final int formId;
  final ShinyMethod method;
  final String? odds;
  final String? places;
  final VoidCallback onHunt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  context.catalogText(method.label, method.labels),
                  style: theme.textTheme.bodyLarge,
                ),
                if (odds case final odds?)
                  Text(
                    odds,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                if (places case final places?)
                  Text(places, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          FilledButton.tonal(
            key: ValueKey('hunt-guide-hunt-${method.id}'),
            onPressed: onHunt,
            child: Text(context.l10n.huntGuideHunt),
          ),
        ],
      ),
    );
  }
}
