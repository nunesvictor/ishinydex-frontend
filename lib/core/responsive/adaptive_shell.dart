import 'package:go_router/go_router.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/responsive/breakpoints.dart';
import 'package:material_ui/material_ui.dart';

class ShellDestination {
  const ShellDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  /// O nome no idioma da tela.
  final String Function(AppLocalizations l10n) label;
  final IconData icon;
  final IconData selectedIcon;
}

final shellDestinations = [
  ShellDestination(
    label: (l10n) => l10n.navPersonalDex,
    icon: Icons.catching_pokemon_outlined,
    selectedIcon: Icons.catching_pokemon,
  ),
  // Caçadas (#246): um destino próprio, para quem caça sem ter um dex.
  ShellDestination(
    label: (l10n) => l10n.huntsTitle,
    icon: Icons.track_changes_outlined,
    selectedIcon: Icons.track_changes,
  ),
  ShellDestination(
    label: (l10n) => l10n.navSpecimens,
    icon: Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2,
  ),
  // Pokédex de consulta (#448): ao lado dos Espécimes, de onde sai o
  // "registrada".
  ShellDestination(
    label: (l10n) => l10n.navPokedex,
    icon: Icons.menu_book_outlined,
    selectedIcon: Icons.menu_book,
  ),
  // Times (#231): o team builder.
  ShellDestination(
    label: (l10n) => l10n.navTeams,
    icon: Icons.groups_outlined,
    selectedIcon: Icons.groups,
  ),
  ShellDestination(
    label: (l10n) => l10n.settingsTitle,
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
  ),
];

/// Índice de Ajustes em [shellDestinations], sempre o último. No compacto,
/// Ajustes fica fora da barra de baixo (o Material recomenda no máximo 5
/// destinos) e abre pela engrenagem no topo das abas (#448).
const settingsDestination = 5;

/// Casca de navegação: NavigationBar no compacto, NavigationRail nos demais.
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({
    required this.navigationShell,
    required this.activity,
    required this.decorateIcon,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  /// Uma faixa fina sobre o conteúdo, colada na navegação: em cima da barra
  /// inferior no compacto e no topo do conteúdo nos demais (ex.: o sync em
  /// andamento). Fica por cima, sem empurrar nada.
  final Widget activity;

  /// Troca o ícone de um destino (pelo índice em [shellDestinations]), por
  /// exemplo para pôr um selo.
  final Widget Function(int index, Widget icon) decorateIcon;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  StatefulNavigationShell get navigationShell => widget.navigationShell;

  /// A última aba fora de Ajustes: para onde o "voltar" de Ajustes leva no
  /// compacto.
  int _lastTab = 0;

  Widget _icon(int index, IconData icon) =>
      widget.decorateIcon(index, Icon(icon));

  /// O conteúdo com a `activity` por cima, no topo ou embaixo.
  Widget _body({required bool atBottom}) => Stack(
    children: [
      Positioned.fill(child: navigationShell),
      Positioned(
        left: 0,
        right: 0,
        top: atBottom ? null : 0,
        bottom: atBottom ? 0 : null,
        child: widget.activity,
      ),
    ],
  );

  void _goTo(int index) => navigationShell.goBranch(
    index,
    initialLocation: index == navigationShell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    final size = WindowSize.of(context);
    final current = navigationShell.currentIndex;
    if (current != settingsDestination) _lastTab = current;
    return ShellScope(
      openSettings: () => _goTo(settingsDestination),
      leaveSettings: () => _goTo(_lastTab),
      decorateSettingsIcon: (icon) =>
          widget.decorateIcon(settingsDestination, icon),
      child: size.isCompact ? _compact() : _expanded(size),
    );
  }

  /// Ajustes ocupa a tela toda, sem a barra (volta pelo botão do topo).
  Widget _compact() {
    final current = navigationShell.currentIndex;
    return Scaffold(
      body: _body(atBottom: true),
      bottomNavigationBar: current == settingsDestination
          ? null
          : NavigationBar(
              selectedIndex: current,
              onDestinationSelected: _goTo,
              destinations: [
                for (final (i, d) in shellDestinations.indexed)
                  if (i != settingsDestination)
                    NavigationDestination(
                      icon: _icon(i, d.icon),
                      selectedIcon: _icon(i, d.selectedIcon),
                      label: d.label(context.l10n),
                    ),
              ],
            ),
    );
  }

  Widget _expanded(WindowSize size) => Scaffold(
    body: Row(
      children: [
        NavigationRail(
          // Estendido só em telas largas: até 1440px, a largura vai para a
          // grade da box.
          extended: size.isLarge,
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: _goTo,
          labelType: size.isLarge
              ? NavigationRailLabelType.none
              : NavigationRailLabelType.all,
          leading: const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Icon(Icons.auto_awesome),
          ),
          destinations: [
            for (final (i, d) in shellDestinations.indexed)
              NavigationRailDestination(
                icon: _icon(i, d.icon),
                selectedIcon: _icon(i, d.selectedIcon),
                label: Text(d.label(context.l10n)),
              ),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: _body(atBottom: false)),
      ],
    ),
  );
}

/// O que as telas das abas precisam da casca (#448): abrir Ajustes pela
/// engrenagem e voltar dele no compacto.
class ShellScope extends InheritedWidget {
  const ShellScope({
    required this.openSettings,
    required this.leaveSettings,
    required this.decorateSettingsIcon,
    required super.child,
    super.key,
  });

  final VoidCallback openSettings;
  final VoidCallback leaveSettings;

  /// O selo do sync no ícone de Ajustes.
  final Widget Function(Widget icon) decorateSettingsIcon;

  static ShellScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>();

  @override
  bool updateShouldNotify(ShellScope oldWidget) => false;
}

/// A engrenagem de Ajustes no topo das abas, só no compacto (nos demais,
/// Ajustes está na barra lateral). Fora da casca (testes de uma tela só),
/// não aparece.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = ShellScope.maybeOf(context);
    if (scope == null || !WindowSize.of(context).isCompact) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: context.l10n.settingsTitle,
      onPressed: scope.openSettings,
      icon: scope.decorateSettingsIcon(const Icon(Icons.settings_outlined)),
    );
  }
}

/// O "voltar" de Ajustes no compacto, para a última aba; `null` nos demais
/// tamanhos (e fora da casca), para o AppBar não ganhar botão.
Widget? settingsBackButton(BuildContext context) {
  final scope = ShellScope.maybeOf(context);
  if (scope == null || !WindowSize.of(context).isCompact) return null;
  return BackButton(onPressed: scope.leaveSettings);
}
