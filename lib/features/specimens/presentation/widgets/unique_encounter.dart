import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

// Encontro único por save (#458): no USUM, os lendários do Ultra Wormhole
// aparecem uma vez por save. Gasto o encontro, o save não serve mais para
// caçar aquela forma. A pessoa marca isso na ficha ("Pokédex dos jogos") ou
// ao começar uma caçada; o resto do app (o Faltam, a escolha do save) lê a
// marca do save.

/// A cor do selo "1": laranja, para não se confundir com o vermelho do
/// cadeado do shiny lock.
const uniqueBadgeColor = Color(0xFFFFB74D);

/// O selo "1" no canto do ícone do jogo: encontro único por save.
class UniqueBadge extends StatelessWidget {
  const UniqueBadge({this.ring, this.size = 15, super.key});

  /// A cor em volta do selo: a do fundo onde ele está.
  final Color? ring;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: uniqueBadgeColor,
      shape: BoxShape.circle,
      border: ring == null ? null : Border.all(color: ring!, width: 2),
    ),
    child: Text(
      '1',
      style: TextStyle(
        fontSize: size * 0.55,
        height: 1,
        fontWeight: FontWeight.w700,
        color: Colors.black87,
      ),
    ),
  );
}

/// O ícone do jogo com o selo "1" no canto, quando [unique].
class GameIconWithBadge extends StatelessWidget {
  const GameIconWithBadge({
    required this.icon,
    required this.unique,
    this.ring,
    super.key,
  });

  final Widget icon;
  final bool unique;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    if (!unique) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          key: const ValueKey('unique-badge'),
          right: -5,
          top: -5,
          child: UniqueBadge(ring: ring, size: 13),
        ),
      ],
    );
  }
}

/// Marca (ou desmarca) o encontro da forma como gasto no save e recarrega o
/// que depende disso: os saves e as listas de caçada.
Future<void> setEncounterUsed(
  BuildContext context,
  WidgetRef ref,
  Save save,
  int formId, {
  required bool used,
}) async {
  try {
    await ref
        .read(specimenRepositoryProvider)
        .setEncounterUsed(save.id, formId, used: used);
    ref.invalidate(savesProvider);
    ref.read(slotActionsProvider).specimensChanged();
  } on AppFailure catch (failure) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.failureText(failure))));
    }
  }
}

/// Os switches "Já encontrei em `save`" da ficha (#458): um por save do
/// usuário num jogo em que a forma é de encontro único.
class UniqueEncounterSwitches extends ConsumerWidget {
  const UniqueEncounterSwitches({
    required this.formId,
    required this.species,
    required this.versions,
    super.key,
  });

  final int formId;

  /// O nome da espécie, para o "sai das caçadas do Tornadus".
  final String species;

  /// As versões em que a forma é de encontro único.
  final List<String> versions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final saves = [
      for (final s in ref.watch(savesProvider).value ?? const <Save>[])
        if (versions.contains(s.trainer.version)) s,
    ];
    // Material próprio: a linha do jogo tem fundo, que esconderia o toque.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final save in saves)
            SwitchListTile.adaptive(
              key: ValueKey('unique-used-${save.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.uniqueEncounterUsedIn(save.title)),
              subtitle: Text(
                save.usedEncounters.contains(formId)
                    ? l10n.uniqueEncounterUsedHint(species)
                    : l10n.uniqueEncounterFreeHint,
              ),
              value: save.usedEncounters.contains(formId),
              onChanged: (v) =>
                  setEncounterUsed(context, ref, save, formId, used: v),
            ),
        ],
      ),
    );
  }
}

/// O aviso da folha de caçada (#458), com um save de encontro único ainda
/// não gasto: o que acontece se o encontro der errado, e o atalho para
/// marcá-lo.
class UniqueEncounterNotice extends StatelessWidget {
  const UniqueEncounterNotice({
    required this.save,
    required this.species,
    required this.onMarkUsed,
    super.key,
  });

  final Save save;
  final String species;
  final VoidCallback onMarkUsed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      key: const ValueKey('unique-notice'),
      margin: EdgeInsets.zero,
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                const UniqueBadge(size: 22),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${l10n.uniqueEncounterNoticeTitle} ',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text: l10n.uniqueEncounterNoticeBody(
                            versionLabel(save.trainer.version ?? ''),
                            species,
                          ),
                        ),
                      ],
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onMarkUsed,
                child: Text(l10n.uniqueEncounterMarkUsed),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
