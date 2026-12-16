import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/responsive/adaptive_shell.dart';
import 'package:ishinydex/core/widgets/async_views.dart';
import 'package:material_ui/material_ui.dart';

/// Aba Pokédex (#448): a consulta do catálogo (nacional, por geração e por
/// jogo). Nesta etapa, só a aba na navegação; as listas vêm em seguida.
class PokedexPage extends StatelessWidget {
  const PokedexPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l10n.navPokedex),
      actions: const [SettingsButton()],
    ),
    body: EmptyView(message: context.l10n.pokedexComingSoon),
  );
}
