import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ishinydex/core/responsive/adaptive_shell.dart';
import 'package:ishinydex/features/personal_dex/data/last_dex_storage.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:ishinydex/features/personal_dex/presentation/dex_detail_page.dart';
import 'package:ishinydex/features/personal_dex/presentation/dex_list_page.dart';
import 'package:ishinydex/features/personal_dex/presentation/hunts_page.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/form_info_tabs.dart';
import 'package:ishinydex/features/pokedex/presentation/pokedex_page.dart';
import 'package:ishinydex/features/pokedex/presentation/pokedex_species_page.dart';
import 'package:ishinydex/features/settings/presentation/about_page.dart';
import 'package:ishinydex/features/settings/presentation/settings_page.dart';
import 'package:ishinydex/features/shiny_locks/presentation/shiny_locks_page.dart';
import 'package:ishinydex/features/shortcuts/presentation/shortcuts_settings_page.dart';
import 'package:ishinydex/features/specimens/presentation/away_page.dart';
import 'package:ishinydex/features/specimens/presentation/saves_page.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_detail.dart';
import 'package:ishinydex/features/specimens/presentation/specimens_page.dart';
import 'package:ishinydex/features/sync/presentation/sync_page.dart';
import 'package:ishinydex/features/teams/presentation/synergy_page.dart';
import 'package:ishinydex/features/teams/presentation/team_page.dart';
import 'package:ishinydex/features/teams/presentation/teams_page.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Routes {
  /// Entrada do app: redireciona para o último dex usado ([homeLocation]).
  static const home = '/';
  static const dexes = '/dexes';
  static const specimens = '/specimens';
  static const settings = '/settings';

  /// Ajustes → Meus saves.
  static const saves = '$settings/saves';

  /// Ajustes → Atalhos e Siri (#494), só no app do iPhone.
  static const shortcuts = '$settings/shortcuts';

  /// Ajustes → Shiny locks.
  static const shinyLocks = '$settings/shiny-locks';

  /// Ajustes → Sincronização com o Dropbox (só no modo local com a app key).
  static const sync = '$settings/sync';

  /// Ajustes → Sobre o iShinyDex.
  static const about = '$settings/about';

  /// Espécimes fora do HOME, por save.
  static const away = '$specimens/away';

  /// Dex [id]; com [boxId]/[slotId], abre naquela box com o slot selecionado.
  static String dex(int id, {int? boxId, int? slotId}) => Uri(
    path: '$dexes/$id',
    queryParameters: {
      if (boxId != null) 'box': '$boxId',
      if (slotId != null) 'slot': '$slotId',
    }.nullIfEmpty,
  ).toString();

  /// Aba Caçadas (#246), sem depender de dex. Com [dexId], o Faltam usa
  /// aquele shiny dex; com [active], abre na aba Ativas.
  static String hunts({int? dexId, bool active = false}) => Uri(
    path: huntsRoot,
    queryParameters: {
      if (dexId != null) 'dex': '$dexId',
      if (active) 'tab': 'active',
    }.nullIfEmpty,
  ).toString();

  static const huntsRoot = '/hunts';

  /// O dex [id] aberto a partir de um item do Faltam, dentro da aba
  /// Caçadas: o voltar retorna à lista, com os filtros.
  /// Com [species], o slot abre na aba Espécie (#276).
  static String huntsDex(
    int id, {
    int? boxId,
    int? slotId,
    bool species = false,
  }) => Uri(
    path: '$huntsRoot/dex/$id',
    queryParameters: {
      if (boxId != null) 'box': '$boxId',
      if (slotId != null) 'slot': '$slotId',
      if (species) 'tab': 'species',
    }.nullIfEmpty,
  ).toString();

  static String specimen(int id) => '$specimens/$id';

  static const pokedex = '/pokedex';

  static String pokedexSpecies(String name) => '$pokedex/species/$name';

  /// A aba Times (#231).
  static const teams = '/teams';

  static String team(int id) => '$teams/$id';

  /// A sinergia do time [id] (#374).
  static String teamSynergy(int id) => '$teams/$id/synergy';

  /// O membro [index] do time [id] (no compacto, numa tela própria).
  static String teamMember(int id, int index) => '$teams/$id/members/$index';
}

/// Ao entrar no app ([Routes.home]), abre o último dex usado (ou o único);
/// se não der para decidir, fica na lista.
Future<String> homeLocation(Ref ref) async {
  try {
    final dexId = await resolveHomeDexId(
      storage: ref.read(lastDexStorageProvider),
      repository: ref.read(personalDexRepositoryProvider),
    );
    return dexId == null ? Routes.dexes : Routes.dex(dexId);
  } on Object {
    // A lista mostra o erro com "Tentar novamente".
    return Routes.dexes;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: Routes.home,
    routes: [
      // A entrada: decide qual dex abrir (consulta o backend local).
      GoRoute(
        path: Routes.home,
        redirect: (context, state) => homeLocation(ref),
      ),
      StatefulShellRoute.indexedStack(
        // O estado do sync fica sempre à vista: a faixa de "sincronizando"
        // e um selo em Ajustes quando há problema.
        builder: (context, state, shell) => AdaptiveShell(
          navigationShell: shell,
          activity: const SyncActivityBar(),
          decorateIcon: (index, icon) =>
              index == settingsDestination ? SyncBadge(child: icon) : icon,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.dexes,
                builder: (context, state) => const DexListPage(),
                routes: [
                  GoRoute(
                    path: ':dexId',
                    builder: _dexPage,
                    routes: [
                      // Antes da #246, as caçadas ficavam dentro do dex: os
                      // links e atalhos salvos vão para a aba Caçadas.
                      GoRoute(
                        path: 'hunts',
                        redirect: (context, state) => Routes.hunts(
                          dexId: int.tryParse(state.pathParameters['dexId']!),
                          active: state.uri.queryParameters['tab'] == 'active',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.huntsRoot,
                builder: (context, state) {
                  final query = state.uri.queryParameters;
                  final dexId = int.tryParse(query['dex'] ?? '');
                  final active = query['tab'] == 'active';
                  // Um atalho (do dex ou do slot) recria a página com o dex
                  // e a aba pedidos.
                  return HuntsPage(
                    key: ValueKey((dexId, active)),
                    dexId: dexId,
                    initialTab: active ? HuntsTab.active : null,
                  );
                },
                routes: [GoRoute(path: 'dex/:dexId', builder: _dexPage)],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.specimens,
                builder: (context, state) => const SpecimensPage(),
                routes: [
                  // Antes de ':specimenId', que também casaria com "away".
                  GoRoute(
                    path: 'away',
                    builder: (context, state) => const AwayPage(),
                  ),
                  GoRoute(
                    path: ':specimenId',
                    builder: (context, state) => SpecimenDetailPage(
                      specimenId:
                          int.tryParse(state.pathParameters['specimenId']!) ??
                          0,
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Pokédex (#448), entre Espécimes e Times: a mesma ordem de
          // `shellDestinations`.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.pokedex,
                builder: (context, state) => const PokedexPage(),
                routes: [
                  GoRoute(
                    path: 'species/:name',
                    builder: (context, state) => PokedexSpeciesPage(
                      species: state.pathParameters['name']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.teams,
                builder: (context, state) => const TeamsPage(),
                routes: [
                  GoRoute(
                    path: ':teamId',
                    builder: (context, state) => TeamPage(
                      teamId:
                          int.tryParse(state.pathParameters['teamId']!) ?? 0,
                    ),
                    routes: [
                      GoRoute(
                        path: 'synergy',
                        builder: (context, state) => SynergyPage(
                          teamId:
                              int.tryParse(state.pathParameters['teamId']!) ??
                              0,
                        ),
                      ),
                      GoRoute(
                        path: 'members/:index',
                        builder: (context, state) => MemberPage(
                          teamId:
                              int.tryParse(state.pathParameters['teamId']!) ??
                              0,
                          index:
                              int.tryParse(state.pathParameters['index']!) ?? 0,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                builder: (context, state) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: 'saves',
                    builder: (context, state) => const SavesPage(),
                  ),
                  GoRoute(
                    path: 'shiny-locks',
                    builder: (context, state) => const ShinyLocksPage(),
                  ),
                  GoRoute(
                    path: 'about',
                    builder: (context, state) => const AboutPage(),
                  ),
                  GoRoute(
                    path: 'shortcuts',
                    builder: (context, state) => const ShortcutsSettingsPage(),
                  ),
                  GoRoute(
                    path: 'sync',
                    builder: (context, state) => const SyncPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// O dex da URL (`:dexId`); com `box`/`slot`, abre naquela box com o slot
/// selecionado; com `tab=species`, o slot na aba Espécie.
Widget _dexPage(BuildContext context, GoRouterState state) {
  final dexId = int.tryParse(state.pathParameters['dexId']!) ?? 0;
  final query = state.uri.queryParameters;
  final boxId = int.tryParse(query['box'] ?? '');
  final slotId = int.tryParse(query['slot'] ?? '');
  final tab = query['tab'] == 'species'
      ? FormInfoTab.species
      : FormInfoTab.summary;
  // Trocar de dex (ou de slot pedido na URL) recria a página, com box e
  // seleção novas.
  return DexDetailPage(
    key: ValueKey((dexId, boxId, slotId, tab)),
    dexId: dexId,
    initialBoxId: boxId,
    initialSlotId: slotId,
    initialTab: tab,
  );
}

extension on Map<String, String> {
  Map<String, String>? get nullIfEmpty => isEmpty ? null : this;
}
