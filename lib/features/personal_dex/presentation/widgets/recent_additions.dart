import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ishinydex/core/clock.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/responsive/breakpoints.dart';
import 'package:ishinydex/core/widgets/async_views.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:material_ui/material_ui.dart';

/// As últimas adições do [dex] (#447), do menu ⋮. Tela cheia no
/// compacto, diálogo nos demais, como o progresso por geração. Retorna a
/// casa tocada, ou `null`.
Future<Slot?> showRecentAdditions(
  BuildContext context, {
  required PersonalDex dex,
}) {
  final content = RecentAdditionsView(dex: dex);
  return showDialog<Slot>(
    context: context,
    builder: (context) => WindowSize.of(context).isCompact
        ? Dialog.fullscreen(child: content)
        : Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
              child: content,
            ),
          ),
  );
}

/// Um grupo da lista: Hoje, Ontem, Esta semana ou um mês.
enum _Period { today, yesterday, thisWeek, month }

class RecentAdditionsView extends ConsumerWidget {
  const RecentAdditionsView({required this.dex, super.key});

  final PersonalDex dex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
          child: Row(
            children: [
              const CloseButton(),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.recentAdditions,
                      style: theme.textTheme.titleLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      dex.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (ref.watch(recentAdditionsProvider(dex.id))) {
            AsyncData(:final value) => _list(context, ref, value),
            AsyncError(:final error) => ErrorView(
              error: error,
              onRetry: () => ref.invalidate(recentAdditionsProvider(dex.id)),
            ),
            _ => const LoadingView(),
          },
        ),
      ],
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, RecentAdditions value) {
    final undated = value.undated == 0
        ? null
        : Padding(
            key: const ValueKey('recent-undated'),
            padding: const EdgeInsets.all(16),
            child: Text(
              context.l10n.recentAdditionsUndated(value.undated),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
    if (value.slots.isEmpty) {
      return Column(
        children: [
          Expanded(child: EmptyView(message: context.l10n.recentAdditionsNone)),
          ?undated,
        ],
      );
    }
    final now = ref.watch(clockProvider)();
    final locale = context.l10n.localeName;
    final today = DateTime(now.year, now.month, now.day);
    final children = <Widget>[];
    String? group;
    for (final slot in value.slots) {
      final at = slot.depositedAt!.toLocal();
      final period = _periodOf(today, at);
      final title = switch (period) {
        _Period.today => context.l10n.periodToday,
        _Period.yesterday => context.l10n.periodYesterday,
        _Period.thisWeek => context.l10n.periodThisWeek,
        _Period.month => _capitalized(
          (at.year == now.year
                  ? DateFormat.MMMM(locale)
                  : DateFormat.yMMMM(locale))
              .format(at),
        ),
      };
      if (title != group) {
        group = title;
        children.add(_header(context, title));
      }
      children.add(_row(context, slot, at, period, locale));
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 8),
      children: [...children, ?undated],
    );
  }

  static _Period _periodOf(DateTime today, DateTime at) {
    final days = today.difference(DateTime(at.year, at.month, at.day)).inDays;
    return switch (days) {
      <= 0 => _Period.today,
      1 => _Period.yesterday,
      < 7 => _Period.thisWeek,
      _ => _Period.month,
    };
  }

  static String _capitalized(String text) =>
      text[0].toUpperCase() + text.substring(1);

  Widget _header(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );

  Widget _row(
    BuildContext context,
    Slot slot,
    DateTime at,
    _Period period,
    String locale,
  ) {
    // Só casas com espécime têm data, e toda casa de um dex tem forma.
    final form = slot.form!;
    final when = switch (period) {
      _Period.today || _Period.yesterday => DateFormat.Hm(locale),
      _Period.thisWeek => DateFormat.E(locale),
      _Period.month => DateFormat.Md(locale),
    }.format(at);
    return ListTile(
      key: ValueKey('recent-slot-${slot.id}'),
      leading: PokemonSprite(url: slot.spriteUrl, size: 40),
      title: Text(form.displayName),
      subtitle: Text(
        context.l10n.slotPosition(slot.box.name, slot.row + 1, slot.col + 1),
      ),
      trailing: Text(when, style: Theme.of(context).textTheme.bodySmall),
      onTap: () => Navigator.of(context).pop(slot),
    );
  }
}
