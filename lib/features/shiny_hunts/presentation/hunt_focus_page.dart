import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/platform/screen_awake.dart';
import 'package:ishinydex/core/widgets/mark_icons.dart';
import 'package:ishinydex/features/shiny_hunts/domain/hunt_pace.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_card.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/start_hunt_sheet.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:material_ui/material_ui.dart';

/// O modo foco aberto agora e de qual caçada: abrir de novo (pelo widget ou
/// pelos Atalhos, com o app no fundo) reaproveita ele, em vez de empilhar
/// outro igual por cima.
({Route<void> route, int huntId})? _openFocus;

/// Abre o modo foco da caçada [hunt] (#465); ela vira a última usada
/// (#494). Se já há um modo foco aberto, o que estiver por cima dele fecha;
/// sendo de outra caçada, ele dá lugar ao novo.
Future<void> openHuntFocus(BuildContext context, ShinyHunt hunt) async {
  ProviderScope.containerOf(
    context,
    listen: false,
  ).read(lastHuntProvider.notifier).mark(hunt.id);
  // Pelo navegador de cima: cobre o app inteiro, sem a barra de navegação.
  final navigator = Navigator.of(context, rootNavigator: true);
  if (_openFocus case (:final route, :final huntId) when route.isActive) {
    navigator.popUntil((r) => r == route);
    if (huntId == hunt.id) return;
    navigator.pop();
  }
  final route = MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => HuntFocusPage(huntId: hunt.id),
  );
  _openFocus = (route: route, huntId: hunt.id);
  await navigator.push(route);
  if (_openFocus?.route == route) _openFocus = null;
}

/// O modo foco (#465): só a caçada, no cartão de sempre com mais espaço,
/// a tela acesa enquanto ele está aberto e o ritmo da sessão.
///
/// A caçada vem da lista: o +1 daqui é o mesmo do cartão. Quando ela sai
/// das ativas ("Encontrei!", Pausar, excluída), a tela fecha, mas só ao
/// voltar a ser a de cima: o "Encontrei!" ainda abre o cadastro e o card
/// para compartilhar por cima dela.
class HuntFocusPage extends ConsumerStatefulWidget {
  const HuntFocusPage({required this.huntId, super.key});

  final int huntId;

  @override
  ConsumerState<HuntFocusPage> createState() => _HuntFocusPageState();
}

class _HuntFocusPageState extends ConsumerState<HuntFocusPage> {
  final _pace = HuntPace();
  bool _screenOn = false;

  /// Redesenha o ritmo: parado, ele cai com o tempo.
  Timer? _tick;

  /// Ao voltar para o app, pede a tela acesa de novo (#467): o navegador a
  /// solta quando o app vai para o fundo, e o `wakelock_plus` (o NoSleep.js
  /// por baixo) não a pede de volta sozinho. E avisa o ritmo da ida e da
  /// volta, para ele não contar o tempo fora (#479).
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // O ritmo não conta o tempo fora do app (#479).
      onHide: () => _pace.hide(_now()),
      onResume: () {
        _pace.resume(_now());
        setState(() {});
        unawaited(_keepOn());
      },
    );
    unawaited(_keepOn());
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));
  }

  Future<void> _keepOn() async {
    final on = await keepScreenOn();
    if (mounted) setState(() => _screenOn = on);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _lifecycle.dispose();
    unawaited(releaseScreen());
    super.dispose();
  }

  DateTime _now() => ref.read(shinyHuntActionsProvider).now();

  /// Fecha a tela quando ela for a de cima.
  void _closeWhenCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    });
  }

  /// O sprite fica com o que sobra da tela (#478): a altura menos o nome,
  /// o contador, os botões e as linhas do painel que existem (as odds, o
  /// ritmo). No mínimo 96; no máximo, a largura da tela.
  static double _spriteSize(
    BoxConstraints constraints, {
    required int panelLines,
  }) {
    final panel = panelLines == 0 ? 0 : 20 + 40 * panelLines;
    final room = constraints.maxHeight - 370 - panel;
    final widest = constraints.maxWidth - 32;
    return room.clamp(96.0, widest.clamp(96.0, 420.0));
  }

  /// O menu ••• do modo foco (#478): Encontrei!, os detalhes, o intervalo
  /// no +1 (#473), Editar e Pausar.
  Widget _menu(ShinyHunt hunt) {
    final l10n = context.l10n;
    final cooldown = ref.watch(huntCooldownProvider);
    return PopupMenuButton<String>(
      tooltip: l10n.moreActions,
      // O tom mais claro das superfícies (#483): no tema escuro, o Material 3
      // marca a altura do menu pela cor, e o tom padrão é o mesmo do quadro
      // do sprite, que fica atrás dele.
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      onSelected: (action) => switch (action) {
        'found' => unawaited(finishHunt(context, hunt)),
        'details' => unawaited(showHuntDetails(context, hunt)),
        'cooldown' => unawaited(
          ref.read(huntCooldownProvider.notifier).toggle(),
        ),
        'step' => unawaited(showHuntStep(context, hunt)),
        'edit' => unawaited(showHuntSheet(context, editing: hunt)),
        _ => unawaited(
          runHuntAction(
            context,
            () => ref.read(shinyHuntActionsProvider).pause(hunt),
          ),
        ),
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'found',
          child: ListTile(
            leading: const ShinyIcon(size: 22),
            title: Text(l10n.huntFound),
          ),
        ),
        PopupMenuItem(
          value: 'details',
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.huntFocusDetails),
          ),
        ),
        PopupMenuItem(
          value: 'cooldown',
          // Como os outros itens (#483): o ícone na mesma coluna e uma linha
          // de explicação; o aviso dos dois aparelhos fica na dica. O toque é
          // do item do menu (fecha e troca); a chave só mostra.
          child: Tooltip(
            message: l10n.huntCooldownHint,
            child: ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: Text(l10n.huntCooldown),
              subtitle: Text(l10n.huntCooldownShort),
              trailing: IgnorePointer(
                child: Switch(
                  key: const ValueKey('hunt-cooldown-switch'),
                  value: cooldown,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
        PopupMenuItem(
          value: 'step',
          child: ListTile(
            leading: const Icon(Icons.exposure_plus_1),
            title: Text(l10n.huntStepTitle),
            subtitle: Text(l10n.huntStepShort(hunt.step)),
          ),
        ),
        PopupMenuItem(
          value: 'edit',
          child: ListTile(
            leading: const Icon(Icons.edit),
            title: Text(l10n.edit),
          ),
        ),
        PopupMenuItem(
          value: 'pause',
          child: ListTile(
            leading: const Icon(Icons.pause),
            title: Text(l10n.huntPause),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Depender da rota redesenha a tela quando ela volta a ser a de cima.
    ModalRoute.of(context);
    final hunts = ref.watch(shinyHuntsProvider);
    final all = hunts.value ?? const <ShinyHunt>[];
    final hunt = all.where((h) => h.id == widget.huntId).firstOrNull;
    // Ainda carregando, a caçada não sumiu.
    if (hunts.hasValue && (hunt == null || hunt.paused)) _closeWhenCurrent();
    final now = ref.read(shinyHuntActionsProvider).now();
    if (hunt != null) _pace.observe(hunt.count, now);
    final odds = hunt == null ? null : ref.watch(huntOddsProvider)(hunt);
    return Scaffold(
      appBar: AppBar(
        actions: [if (hunt != null) _menu(hunt)],
        leading: IconButton(
          tooltip: context.l10n.huntFocusClose,
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
        title: _screenOn
            ? DecoratedBox(
                key: const ValueKey('focus-screen-on'),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Text(
                    context.l10n.huntFocusScreenOn,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              )
            : null,
      ),
      body: hunt == null
          ? const SizedBox.shrink()
          : SafeArea(
              top: false,
              // O cartão ocupa a tela toda, com os botões no pé, perto do
              // polegar; numa tela baixa (deitado), ela rola.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final card = HuntCard(
                    hunt: hunt,
                    focus: true,
                    spriteSize: _spriteSize(
                      constraints,
                      panelLines: (odds == null ? 0 : 1) + (hunt.timed ? 0 : 1),
                    ),
                    locked: all.any((h) => h.running && h.id != hunt.id),
                    below: hunt.timed
                        ? null
                        : HuntPacePanel(
                            hunt: hunt,
                            odds: odds,
                            perHour: _pace.perHour(now),
                          ),
                  );
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 560,
                          minHeight: constraints.maxHeight - 16,
                        ),
                        child: IntrinsicHeight(child: card),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

/// O ritmo da sessão (#465): encontros por hora (na unidade da caçada) e
/// o tempo até as três próximas marcas inteiras das odds, nesse ritmo.
/// Antes de alguns +1, "medindo…".
class HuntPacePanel extends StatelessWidget {
  const HuntPacePanel({
    required this.hunt,
    required this.odds,
    required this.perHour,
    super.key,
  });

  final ShinyHunt hunt;
  final HuntOdds? odds;
  final double? perHour;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final perHour = this.perHour;
    if (perHour == null) {
      return Column(
        key: const ValueKey('hunt-pace-measuring'),
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(l10n.paceMeasuring, style: theme.textTheme.titleSmall),
          Text(l10n.paceMeasuringHint, style: theme.textTheme.bodySmall),
        ],
      );
    }
    final marks = switch (odds) {
      (:final rule, :final hasCharm) => nextOddsMarks(
        hunt,
        rule,
        hasCharm: hasCharm,
        // Só a próxima marca: com três, o pior caso quebrava em duas linhas
        // (#469).
        count: 1,
      ),
      null => const <OddsMark>[],
    };
    final number = NumberFormat.decimalPattern(l10n.localeName);
    final small = theme.textTheme.bodySmall;
    // Duas linhas (#467): o ritmo com o tempo da sessão, e a próxima marca.
    // Na unidade "cadeia", o ritmo é de encontros, como o número (#469).
    final unit = switch (odds) {
      (:final rule, hasCharm: _) when rule.hasChain && hunt.unit == 'chains' =>
        l10n.unitEncounters,
      _ => l10n.huntUnit(hunt.unit),
    };
    final strong = small?.copyWith(fontWeight: FontWeight.w600);
    // Uma linha (#478): o ritmo da sessão e, à direita, a próxima marca,
    // com os encontros que faltam (#477) e o tempo nesse ritmo.
    return Wrap(
      key: const ValueKey('hunt-pace'),
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: l10n.pacePerHour(number.format(perHour.round()), unit),
                style: theme.textTheme.titleSmall,
              ),
              TextSpan(text: ' ${l10n.paceSession}', style: small),
            ],
          ),
        ),
        for (final mark in marks)
          Text.rich(
            key: ValueKey('hunt-pace-mark-${mark.multiple}'),
            TextSpan(
              children: [
                TextSpan(text: '${l10n.paceUntil(mark.multiple)}: '),
                ...switch (mark.steps) {
                  final steps? => [
                    TextSpan(text: l10n.paceLeft(number.format(steps))),
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: timerLabel(
                        Duration(minutes: (steps / perHour * 60).ceil()),
                      ),
                      style: strong,
                    ),
                  ],
                  null => [TextSpan(text: l10n.paceUnreachable, style: strong)],
                },
              ],
            ),
            style: small,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}
