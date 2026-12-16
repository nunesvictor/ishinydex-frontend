import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/core/widgets/async_views.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/core/widgets/type_chip.dart';
import 'package:ishinydex/features/catalog/catalog_providers.dart';
import 'package:ishinydex/features/catalog/domain/catalog.dart';
import 'package:ishinydex/features/personal_dex/presentation/dex_labels.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/form_sheet.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/species_info.dart';
import 'package:ishinydex/features/teams/teams_providers.dart';
import 'package:material_ui/material_ui.dart';

/// A ficha da espécie na Pokédex (#448): tipos, geração, o "registrada",
/// as formas (com ✓ nas que o usuário tem) e as pokédex dos jogos em que
/// ela está. Os dados completos ficam na ficha da forma que já existe.
class PokedexSpeciesPage extends ConsumerWidget {
  const PokedexSpeciesPage({required this.species, super.key});

  /// O nome da espécie (`vivillon`), como na rota.
  final String species;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogLoadProvider)?.catalog;
    final found = catalog?.speciesNamed(species);
    return Scaffold(
      appBar: AppBar(
        title: Text(found?.displayName ?? context.l10n.navPokedex),
      ),
      body: catalog == null || found == null
          ? EmptyView(message: context.l10n.pokedexSpeciesNotFound)
          : switch (ref.watch(ownedFormsProvider)) {
              AsyncData(value: final owned) => _Body(
                catalog: catalog,
                species: found,
                owned: owned,
              ),
              AsyncError(:final error) => ErrorView(
                error: error,
                onRetry: () => ref.invalidate(ownedFormsProvider),
              ),
              _ => const LoadingView(),
            },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.catalog,
    required this.species,
    required this.owned,
  });

  final Catalog catalog;
  final CatalogSpecies species;
  final Set<int> owned;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final main = catalog.formRef(species.defaultForm);
    final mine = species.forms.where(owned.contains).length;
    final games = catalog.pokedexesOf(species.defaultForm);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: PokemonSprite(
                url: main.spriteUrl,
                size: 112,
                semanticLabel: species.displayName,
              ),
            ),
            Text(
              [species.displayName, species.dexNumber].join('  '),
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final type in catalog.formTypes(species.defaultForm))
                  TypeChip(type),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.generation(species.generation),
              style: muted,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              mine == 0
                  ? l10n.pokedexNotRegistered
                  : l10n.pokedexRegisteredForms(mine, species.forms.length),
              style: theme.textTheme.titleSmall?.copyWith(
                color: mine == 0 ? null : theme.colorScheme.primary,
              ),
              textAlign: TextAlign.center,
            ),
            Center(
              child: TextButton.icon(
                onPressed: () => showFormSheet(context, main),
                icon: const Icon(Icons.arrow_forward),
                iconAlignment: IconAlignment.end,
                label: Text(l10n.pokedexFullSheet),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.pokedexFormsTitle(species.forms.length),
              style: theme.textTheme.titleMedium,
            ),
            Text(l10n.pokedexFormsHint, style: muted),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in species.forms)
                  _FormTile(
                    catalog: catalog,
                    formId: id,
                    owned: owned.contains(id),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(l10n.pokedexInGames, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (games.isEmpty)
              Text(l10n.pokedexInNoGame, style: muted)
            else
              PokedexGames(games),
          ],
        ),
      ),
    );
  }
}

/// Uma forma da espécie: o sprite, o nome da forma e o ✓ de quem a tem.
/// Tocar abre a ficha completa dela.
class _FormTile extends StatelessWidget {
  const _FormTile({
    required this.catalog,
    required this.formId,
    required this.owned,
  });

  final Catalog catalog;
  final int formId;
  final bool owned;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final form = catalog.formRef(formId);
    final label = form.formName.isEmpty
        ? form.displayName
        : prettifyName(form.formName);
    return SizedBox(
      width: 96,
      child: Card.outlined(
        key: ValueKey('pokedex-form-$formId'),
        margin: EdgeInsets.zero,
        color: owned ? theme.colorScheme.secondaryContainer : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showFormSheet(context, form),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                Stack(
                  children: [
                    PokemonSprite(url: form.spriteUrl, size: 56),
                    if (owned)
                      Positioned(
                        right: 0,
                        top: 0,
                        child: Icon(
                          Icons.check_circle,
                          size: 18,
                          color: theme.colorScheme.primary,
                          semanticLabel: context.l10n.pokedexRegisteredOne,
                        ),
                      ),
                  ],
                ),
                Text(
                  label,
                  style: theme.textTheme.labelSmall,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
