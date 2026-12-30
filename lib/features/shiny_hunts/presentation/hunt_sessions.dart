import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/features/shiny_hunts/domain/hunt_log.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:material_ui/material_ui.dart';

/// As sessões da caçada aberta, nos detalhes (#508): tempo ativo, dias
/// caçados, sessões, a sessão de agora, os últimos 14 dias e os dias mais
/// recentes.
class HuntSessionsPanel extends ConsumerWidget {
  const HuntSessionsPanel({required this.hunt, super.key});

  final ShinyHunt hunt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final stats = ref.watch(huntStatsProvider(hunt.id));
    final now = ref.read(clockProvider)();
    final number = NumberFormat.decimalPattern(l10n.localeName);
    String time(Duration d) => l10n.huntCount(d.inMinutes, 'hours');
    String counted(int n) =>
        hunt.timed ? l10n.huntCount(n, 'hours') : l10n.huntCount(n, hunt.unit);
    final title = Text(
      l10n.huntSessionsTitle,
      style: theme.textTheme.titleSmall,
    );
    if (stats.isEmpty) {
      return Column(
        key: const ValueKey('hunt-sessions'),
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          title,
          Text(l10n.huntNoSessions, style: theme.textTheme.bodyMedium),
        ],
      );
    }
    final today = huntDay(now);
    final recent = (stats.perDay.keys.toList()..sort((a, b) => b.compareTo(a)))
        .take(3);
    String dayName(DateTime day) => switch (today.difference(day).inHours) {
      < 12 => l10n.huntToday,
      < 36 => l10n.huntYesterday,
      _ => DateFormat.MMMd(l10n.localeName).format(day),
    };
    Duration dayTime(DateTime day) =>
        (stats.daySessions[day] ?? const <HuntSession>[]).fold(
          Duration.zero,
          (sum, s) => sum + s.active,
        );
    final current = stats.current;
    final bars = stats.lastDays(now, 14);
    final top = bars.map((b) => b.value).fold(0, max);
    return Column(
      key: const ValueKey('hunt-sessions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        title,
        Row(
          spacing: 8,
          children: [
            _Tile(value: time(stats.active), label: l10n.huntActiveTime),
            _Tile(
              value: number.format(stats.days),
              label: l10n.huntDaysHunted(stats.days),
            ),
            _Tile(
              value: number.format(stats.sessions.length),
              label: l10n.huntSessionsLabel(stats.sessions.length),
            ),
          ],
        ),
        if (current != null)
          _Box(
            key: const ValueKey('hunt-session-now'),
            title: l10n.huntSessionNow,
            child: Text(
              [
                if (hunt.timed)
                  l10n.huntSessionLineTimed(time(current.active))
                else
                  l10n.huntSessionLine(
                    time(current.active),
                    counted(current.count),
                  ),
                if (current.count > 0 && current.active.inSeconds > 0)
                  l10n.huntPerHour(
                    number.format(
                      (current.count * 3600 / current.active.inSeconds).round(),
                    ),
                  ),
              ].join(' · '),
              style: theme.textTheme.titleSmall,
            ),
          ),
        if (!hunt.timed)
          _Box(
            title: l10n.huntLastDays,
            child: SizedBox(
              key: const ValueKey('hunt-session-bars'),
              height: 64,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 4,
                children: [
                  for (final (i, bar) in bars.indexed)
                    Expanded(
                      child: Tooltip(
                        message: '${dayName(bar.day)}: ${counted(bar.value)}',
                        child: Container(
                          height: top == 0
                              ? 3
                              : max(3, 64 * bar.value / top).toDouble(),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            color: bar.value == 0
                                ? theme.colorScheme.surfaceContainerHighest
                                : i == bars.length - 1
                                ? theme.colorScheme.primary
                                : theme.colorScheme.primary.withValues(
                                    alpha: 0.55,
                                  ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Card.filled(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              // Uma linha por dia: o dia à esquerda e o resto à direita,
              // quebrando se não couber (a ListTile não quebra o fim).
              for (final day in recent)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    spacing: 12,
                    children: [
                      Text(dayName(day), style: theme.textTheme.bodyLarge),
                      Expanded(
                        child: Text(
                          [
                            l10n.huntSessionsCount(
                              stats.daySessions[day]?.length ?? 0,
                            ),
                            if (dayTime(day) case final t
                                when t > Duration.zero)
                              time(t),
                            if (!hunt.timed) counted(stats.perDay[day]!),
                          ].join(' · '),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card.filled(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: theme.textTheme.titleLarge),
              ),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text(
              title,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// O resumo da caçada no espécime (#508): o texto e, recolhida, a contagem
/// por dia.
class HuntSummary extends StatefulWidget {
  const HuntSummary({required this.hunt, super.key});

  final HuntRecord hunt;

  @override
  State<HuntSummary> createState() => _HuntSummaryState();
}

class _HuntSummaryState extends State<HuntSummary> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final hunt = widget.hunt;
    final perDay = hunt.perDay ?? const <String, int>{};
    final timed = hunt.unit == 'hours';
    String counted(int n) => l10n.huntCount(n, timed ? 'hours' : hunt.unit);
    final active = Duration(seconds: hunt.activeSeconds ?? 0);
    final total = perDay.values.fold(0, (a, b) => a + b);
    final best = perDay.entries
        .where((e) => e.value > 0)
        .fold<MapEntry<String, int>?>(
          null,
          (b, e) => b == null || e.value > b.value ? e : b,
        );
    final dateOf = DateFormat.MMMd(l10n.localeName);
    String date(String key) => dateOf.format(DateTime.parse(key));
    final text = [
      l10n.huntSummary(
        l10n.huntDaysCount(perDay.length),
        l10n.huntSessionsCount(hunt.sessions ?? 0),
        l10n.huntCount(active.inMinutes, 'hours'),
      ),
      if (!timed && total > 0 && active.inSeconds > 0)
        l10n.huntSummaryRate(
          counted((total * 3600 / active.inSeconds).round()),
        ),
      if (!timed && best != null)
        l10n.huntSummaryBest(date(best.key), counted(best.value)),
    ].join(' ');
    final days = perDay.keys.toList()..sort();
    return Column(
      key: const ValueKey('hunt-summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          l10n.huntSummaryTitle,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(text, style: theme.textTheme.bodyMedium),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => setState(() => _open = !_open),
          child: Text(_open ? l10n.huntHideByDay : l10n.huntSeeByDay),
        ),
        if (_open)
          for (final day in days)
            Row(
              children: [
                Expanded(
                  child: Text(date(day), style: theme.textTheme.bodySmall),
                ),
                Text(counted(perDay[day]!), style: theme.textTheme.bodySmall),
              ],
            ),
      ],
    );
  }
}
