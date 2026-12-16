import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/responsive/adaptive_shell.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/core/widgets/async_views.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/core/widgets/type_chip.dart';
import 'package:ishinydex/fake/fake_backend.dart' show slugSearch;
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/personal_dex/presentation/dex_labels.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/dex_recipe_picker.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:ishinydex/features/teams/teams_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Qual lista a Pokédex mostra.
enum PokedexMode { national, generation, game }

/// O filtro de situação: todas, as que faltam ou as registradas.
enum PokedexStatus { all, missing, registered }

/// Uma linha da lista: a espécie, o número na pokédex do jogo (só no modo
/// por jogo) e o título da pokédex, na primeira linha de cada uma.
typedef _Entry = ({CatalogSpecies species, int? number, GameDexList? section});

/// Aba Pokédex (#448): a consulta do catálogo (nacional, por geração e por
/// jogo). A única informação do usuário é o "registrada": ter um espécime
/// de qualquer forma da espécie, em qualquer lugar.
class PokedexPage extends ConsumerStatefulWidget {
  const PokedexPage({super.key});

  @override
  ConsumerState<PokedexPage> createState() => _PokedexPageState();
}

class _PokedexPageState extends ConsumerState<PokedexPage> {
  PokedexMode _mode = PokedexMode.national;
  String? _generation;
  String? _game;
  PokedexStatus _status = PokedexStatus.all;
  String? _type;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogLoadProvider)?.catalog;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.navPokedex),
        actions: const [SettingsButton()],
      ),
      body: catalog == null || catalog.pokedexSpecies.isEmpty
          ? EmptyView(message: context.l10n.pokedexNeedsCatalog)
          : switch (ref.watch(ownedFormsProvider)) {
              AsyncData(value: final owned) => _content(catalog, owned),
              AsyncError(:final error) => ErrorView(
                error: error,
                onRetry: () => ref.invalidate(ownedFormsProvider),
              ),
              _ => const LoadingView(),
            },
    );
  }

  /// As linhas da lista escolhida, antes dos filtros.
  List<_Entry> _entries(Catalog catalog) {
    switch (_mode) {
      case PokedexMode.national:
        return [
          for (final s in catalog.pokedexSpecies)
            (species: s, number: null, section: null),
        ];
      case PokedexMode.generation:
        final generation = _generation ?? catalog.pokedexGenerations.first;
        return [
          for (final s in catalog.pokedexSpecies)
            if (s.generation == generation)
              (species: s, number: null, section: null),
        ];
      case PokedexMode.game:
        // Sem escolha, o jogo mais recente.
        final game = _game ?? catalog.dexGames.last;
        return [
          for (final dex in catalog.gameDexLists(game))
            for (final (i, e) in dex.entries.indexed)
              (
                species: e.species,
                number: e.number,
                section: i == 0 ? dex : null,
              ),
        ];
    }
  }

  bool _passes(Catalog catalog, _Entry entry, Set<int> owned) {
    final species = entry.species;
    final registered = species.registeredIn(owned);
    if (_status == PokedexStatus.missing && registered) return false;
    if (_status == PokedexStatus.registered && !registered) return false;
    if (_type case final type?
        when !catalog.formTypes(species.defaultForm).contains(type)) {
      return false;
    }
    final text = _search.text.trim().toLowerCase();
    if (text.isEmpty) return true;
    final number = int.tryParse(text.replaceFirst('#', ''));
    if (number != null) {
      return species.nationalNumber == number || entry.number == number;
    }
    return species.name.contains(slugSearch(text));
  }

  Widget _content(Catalog catalog, Set<int> owned) {
    final all = _entries(catalog);
    // A pokédex filtrada pode perder a primeira linha: o título passa para
    // a primeira que sobrou dela.
    final rows = <_Entry>[];
    GameDexList? current;
    GameDexList? lastShown;
    for (final e in all) {
      current = e.section ?? current;
      if (!_passes(catalog, e, owned)) continue;
      rows.add((
        species: e.species,
        number: e.number,
        section: identical(lastShown, current) ? null : current,
      ));
      lastShown = current;
    }
    final registered = all.where((e) => e.species.registeredIn(owned)).length;
    final header = _Controls(
      catalog: catalog,
      mode: _mode,
      generation: _generation ?? catalog.pokedexGenerations.first,
      game: _game ?? catalog.dexGames.lastOrNull,
      status: _status,
      type: _type,
      search: _search,
      total: all.length,
      registered: registered,
      onMode: (mode) => setState(() => _mode = mode),
      onGeneration: (g) => setState(() => _generation = g),
      onGame: (g) => setState(() => _game = g),
      onStatus: (s) => setState(() => _status = s),
      onType: (t) => setState(() => _type = t),
      onSearch: () => setState(() {}),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) return header;
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  context.l10n.pokedexNoResults,
                  textAlign: TextAlign.center,
                ),
              );
            }
            final row = rows[i - 1];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (row.section case final section?)
                  _SectionHeader(section: section),
                _SpeciesRow(
                  catalog: catalog,
                  entry: row,
                  registered: row.species.registeredIn(owned),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// O topo da lista: a lista escolhida, o progresso e os filtros. Rola com
/// a lista, para sobrar espaço no celular.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.catalog,
    required this.mode,
    required this.generation,
    required this.game,
    required this.status,
    required this.type,
    required this.search,
    required this.total,
    required this.registered,
    required this.onMode,
    required this.onGeneration,
    required this.onGame,
    required this.onStatus,
    required this.onType,
    required this.onSearch,
  });

  final Catalog catalog;
  final PokedexMode mode;
  final String generation;
  final String? game;
  final PokedexStatus status;
  final String? type;
  final TextEditingController search;
  final int total;
  final int registered;
  final ValueChanged<PokedexMode> onMode;
  final ValueChanged<String> onGeneration;
  final ValueChanged<String> onGame;
  final ValueChanged<PokedexStatus> onStatus;
  final ValueChanged<String?> onType;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final games = catalog.dexGames;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          SegmentedButton<PokedexMode>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: PokedexMode.national,
                label: Text(l10n.pokedexNational),
              ),
              ButtonSegment(
                value: PokedexMode.generation,
                label: Text(l10n.pokedexGenerations),
              ),
              if (games.isNotEmpty)
                ButtonSegment(
                  value: PokedexMode.game,
                  label: Text(l10n.pokedexGames),
                ),
            ],
            selected: {mode},
            onSelectionChanged: (s) => onMode(s.single),
          ),
          if (mode == PokedexMode.generation)
            DropdownButtonFormField<String>(
              key: const ValueKey('pokedex-generation'),
              initialValue: generation,
              decoration: InputDecoration(labelText: l10n.pokedexGeneration),
              items: [
                for (final g in catalog.pokedexGenerations)
                  DropdownMenuItem(value: g, child: Text(l10n.generation(g))),
              ],
              onChanged: (g) => onGeneration(g!),
            ),
          if (mode == PokedexMode.game)
            DropdownButtonFormField<String>(
              key: const ValueKey('pokedex-game'),
              initialValue: game,
              decoration: InputDecoration(labelText: l10n.pokedexGame),
              items: [
                // Do mais recente ao mais antigo, como no dex por jogo.
                for (final g in games.reversed)
                  DropdownMenuItem(
                    value: g,
                    child: Text(gameLabel(catalog, g)),
                  ),
              ],
              onChanged: (g) => onGame(g!),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.pokedexSpeciesCount(total),
                style: theme.textTheme.titleMedium,
              ),
              Text(
                l10n.pokedexProgress(
                  registered,
                  percentOf(registered, total),
                  total - registered,
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          TextField(
            controller: search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l10n.pokedexSearchHint,
              isDense: true,
            ),
            onChanged: (_) => onSearch(),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (value, label) in [
                (PokedexStatus.all, l10n.pokedexAll),
                (PokedexStatus.missing, l10n.pokedexMissing),
                (PokedexStatus.registered, l10n.pokedexRegistered),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: status == value,
                  onSelected: (_) => onStatus(value),
                ),
              DropdownButton<String?>(
                key: const ValueKey('pokedex-type'),
                value: type,
                hint: Text(l10n.pokedexAnyType),
                items: [
                  DropdownMenuItem(child: Text(l10n.pokedexAnyType)),
                  for (final t in catalog.options.type)
                    DropdownMenuItem(
                      value: t.value,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [TypeIcon(t.value), Text(l10n.choice(t))],
                      ),
                    ),
                ],
                onChanged: onType,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// O título de uma pokédex no modo por jogo, com a marca de DLC.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.section});

  final GameDexList section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        spacing: 8,
        children: [
          Flexible(
            child: Text(
              context.catalogText(section.label, section.labels),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          if (section.dlc)
            Text(
              context.l10n.pokedexDlc,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _SpeciesRow extends StatelessWidget {
  const _SpeciesRow({
    required this.catalog,
    required this.entry,
    required this.registered,
  });

  final Catalog catalog;
  final _Entry entry;
  final bool registered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final species = entry.species;
    final form = catalog.formRef(species.defaultForm);
    final regional = entry.number == null
        ? null
        : '#${'${entry.number}'.padLeft(3, '0')}';
    return ListTile(
      key: ValueKey('pokedex-${species.name}'),
      leading: PokemonSprite(url: form.spriteUrl, size: 40),
      title: Text(species.displayName),
      subtitle: Row(
        spacing: 4,
        children: [
          Text(
            [?regional, species.dexNumber].join(' · '),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(width: 4),
          for (final type in catalog.formTypes(species.defaultForm))
            TypeIcon(type, size: 16),
        ],
      ),
      trailing: registered
          ? Icon(
              Icons.check_circle,
              color: theme.colorScheme.primary,
              semanticLabel: context.l10n.pokedexRegisteredOne,
            )
          : Text(
              context.l10n.pokedexMissingOne,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
      onTap: () => context.go(Routes.pokedexSpecies(species.name)),
    );
  }
}
