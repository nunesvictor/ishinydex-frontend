import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:ishinydex/features/shortcuts/shortcuts_providers.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Ajustes → Atalhos e Siri (#494): a caçada que recebe o +1, a vibração e
/// como ligar o +1 ao Botão de Ação, ao toque nas costas e à Siri. Só no
/// app do iPhone.
class ShortcutsSettingsPage extends ConsumerWidget {
  const ShortcutsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final settings = ref.watch(shortcutsSettingsProvider);
    final notifier = ref.read(shortcutsSettingsProvider.notifier);
    final hunts = shortcutHunts(
      ref.watch(shinyHuntsProvider).value ?? const [],
    );
    final listed = [
      for (final h in hunts)
        (
          id: h.id,
          name: shortcutHuntName(h),
          count: 0,
          unit: '',
          sprite: null,
          odds: null,
          game: null,
          step: 1,
        ),
    ];
    final last = defaultShortcutHunt(
      listed,
      fixed: null,
      last: ref.watch(lastHuntProvider),
    );
    final lastName = listed.where((h) => h.id == last).firstOrNull?.name;
    // A escolhida que não está mais ativa volta a ser "a última usada".
    final fixed = listed.any((h) => h.id == settings.fixedHunt)
        ? settings.fixedHunt
        : null;
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsShortcuts)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(l10n.shortcutsIntro),
          ),
          section(l10n.shortcutsTarget),
          RadioGroup<int?>(
            groupValue: fixed,
            onChanged: (id) => unawaited(notifier.setFixedHunt(id)),
            child: Column(
              children: [
                RadioListTile<int?>(
                  value: null,
                  title: Text(l10n.shortcutsLastHunt),
                  subtitle: Text(
                    lastName == null
                        ? l10n.shortcutsNoHunt
                        : l10n.shortcutsLastHuntNow(lastName),
                  ),
                ),
                for (final h in listed)
                  RadioListTile<int?>(value: h.id, title: Text(h.name)),
              ],
            ),
          ),
          const Divider(),
          SwitchListTile(
            title: Text(l10n.shortcutsVibrate),
            subtitle: Text(l10n.shortcutsVibrateSubtitle),
            value: settings.vibrate,
            onChanged: (on) => unawaited(notifier.setVibrate(on: on)),
          ),
          const Divider(),
          section(l10n.shortcutsHowTo),
          for (final step in [
            l10n.shortcutsStepAction,
            l10n.shortcutsStepBackTap,
            l10n.shortcutsStepSiri,
          ])
            ListTile(dense: true, title: Text(step)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: FilledButton.icon(
              icon: const Icon(Icons.open_in_new),
              label: Text(l10n.shortcutsOpenApp),
              onPressed: () => ref.read(openLinkProvider)('shortcuts://'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.shortcutsNote,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
