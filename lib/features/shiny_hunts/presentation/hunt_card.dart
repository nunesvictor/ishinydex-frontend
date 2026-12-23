import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/widgets/game_icon.dart';
import 'package:ishinydex/core/widgets/mark_icons.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/core/widgets/shiny_charm_icon.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';
import 'package:ishinydex/features/shiny_hunts/domain/shiny_odds.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/hunt_focus_page.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/shiny_compare.dart';
import 'package:ishinydex/features/shiny_hunts/presentation/start_hunt_sheet.dart';
import 'package:ishinydex/features/shiny_hunts/shiny_hunt_providers.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/hunt_share_sheet.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_form_page.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_labels.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/home_tag.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/hunt_share_card.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

void _notify(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

/// Roda uma ação da caçada e mostra a falha, se houver.
Future<void> runHuntAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } on AppFailure catch (failure) {
    if (context.mounted) _notify(context, context.failureText(failure));
  }
}

/// "Encontrei!": abre o cadastro do espécime preenchido pela caçada; ao
/// salvar, a caçada sai da lista (o formulário a apaga) e a folha oferece o
/// card para compartilhar (#243).
Future<void> finishHunt(BuildContext context, ShinyHunt hunt) async {
  // Caçada de uma pré-evolução (#315): em que forma ele está agora?
  var form = hunt.formRef!;
  if (hunt.goalRef case final goal?) {
    final container = ProviderScope.containerOf(context, listen: false);
    final before = container.read(preEvolutionsProvider)(goal.id);
    final forms = [...before.skipWhile((f) => f.id != form.id), goal];
    final picked = await showDialog<FormRef>(
      context: context,
      builder: (_) => _CurrentFormDialog(forms: forms),
    );
    if (picked == null || !context.mounted) return;
    form = picked;
  }
  final saved = await Navigator.of(context).push(
    MaterialPageRoute<Specimen>(
      builder: (_) =>
          SpecimenFormPage(form: form, fromHunt: hunt, depositAfterSave: false),
    ),
  );
  if (saved == null || HuntShareData.of(saved) == null || !context.mounted) {
    return;
  }
  await showHuntShareSheet(context, saved, found: true);
}

/// "Em que forma ele está agora?" (#315): da forma caçada ao objetivo; o
/// objetivo vem marcado.
class _CurrentFormDialog extends StatefulWidget {
  const _CurrentFormDialog({required this.forms});

  final List<FormRef> forms;

  @override
  State<_CurrentFormDialog> createState() => _CurrentFormDialogState();
}

class _CurrentFormDialogState extends State<_CurrentFormDialog> {
  late FormRef _picked = widget.forms.last;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.huntCurrentFormQuestion),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.l10n.huntCurrentFormHint),
        RadioGroup<int>(
          groupValue: _picked.id,
          onChanged: (id) => setState(
            () => _picked = widget.forms.firstWhere((f) => f.id == id),
          ),
          child: Column(
            children: [
              for (final f in widget.forms)
                RadioListTile(
                  key: ValueKey('current-form-${f.id}'),
                  value: f.id,
                  contentPadding: EdgeInsets.zero,
                  secondary: PokemonSprite(
                    url: f.spriteFor(shiny: true),
                    size: 40,
                  ),
                  title: Text(f.displayName),
                ),
            ],
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.cancel),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_picked),
        child: Text(context.l10n.continueAction),
      ),
    ],
  );
}

/// Um cartão de caçada (#164): sprite, jogo e método, desde quando, e a
/// contagem com +1 grande (mobile first), −1 e tocar no número para
/// digitar; em horas, o cronômetro. Pausada: Retomar ou Excluir. [locked]:
/// outro cronômetro roda, e os controles ficam desabilitados.
///
/// Tocar no nome ou no jogo abre o modo foco (#465), como o item do menu.
/// No modo foco ([focus]), o cartão ocupa a tela: sprite, nome e +1
/// maiores, sem o item do menu, e [below] logo abaixo das odds (o ritmo).
class HuntCard extends ConsumerStatefulWidget {
  const HuntCard({
    required this.hunt,
    this.locked = false,
    this.focus = false,
    this.below,
    super.key,
  });

  final ShinyHunt hunt;
  final bool locked;
  final bool focus;
  final Widget? below;

  @override
  ConsumerState<HuntCard> createState() => _HuntCardState();
}

class _HuntCardState extends ConsumerState<HuntCard> {
  Timer? _tick;

  /// Segurar +1/−1 (#209): o passo de cada repetição, os passos já dados e
  /// o que ainda não foi gravado. A contagem mostra o pendente na hora; a
  /// gravação é uma só, ao soltar.
  Timer? _repeat;
  int _repeats = 0;
  int _pending = 0;

  /// A contagem editada no lugar (#281): o número do cartão é o próprio
  /// campo. Tocar nele o seleciona; Enter, o "OK" do iPhone ou tocar fora
  /// gravam; Esc cancela.
  final _count = TextEditingController();
  late final _countFocus = FocusNode()..addListener(_onCountFocus);
  bool _cancelled = false;

  /// A gravação do valor digitado, enquanto não chega a caçada nova: o +1
  /// tocado logo depois espera por ela e soma em cima.
  Future<ShinyHunt>? _committing;

  /// Os primeiros passos vão devagar; depois, acelera.
  static const _slowRepeats = 4;
  static const _slow = Duration(milliseconds: 400);
  static const _fast = Duration(milliseconds: 100);

  @override
  void initState() {
    super.initState();
    _syncTick();
  }

  @override
  void didUpdateWidget(HuntCard old) {
    super.didUpdateWidget(old);
    // A contagem gravada chegou: o pendente do segurar já está nela.
    if (old.hunt.count != widget.hunt.count && _repeat?.isActive != true) {
      _pending = 0;
    }
    if (old.hunt != widget.hunt) _committing = null;
    _syncTick();
  }

  /// Com o cronômetro rodando, redesenha a cada 30 s.
  void _syncTick() {
    if (widget.hunt.running && _tick == null) {
      _tick = Timer.periodic(
        const Duration(seconds: 30),
        (_) => setState(() {}),
      );
    } else if (!widget.hunt.running) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _repeat?.cancel();
    _count.dispose();
    _countFocus.dispose();
    super.dispose();
  }

  void _startRepeat(int step) {
    _repeats = 0;
    _repeatStep(step);
  }

  void _repeatStep(int step) {
    // O −1 para no 0.
    if (widget.hunt.count + _pending + step < 0) return;
    setState(() => _pending += step);
    unawaited(HapticFeedback.selectionClick());
    _repeats++;
    _repeat = Timer(
      _repeats < _slowRepeats ? _slow : _fast,
      () => _repeatStep(step),
    );
  }

  /// Soltou: grava de uma vez o que andou. O pendente fica na tela até a
  /// contagem gravada chegar (ou a gravação falhar), sem piscar o valor
  /// antigo.
  void _endRepeat() {
    _repeat?.cancel();
    final delta = _pending;
    if (delta == 0) return;
    unawaited(
      runHuntAction(context, () => _add(delta)).whenComplete(() {
        if (mounted) setState(() => _pending = 0);
      }),
    );
  }

  /// O botão de [step] com o segurar que repete.
  Widget _repeating(int step, {required bool enabled, required Widget child}) =>
      GestureDetector(
        onLongPressStart: enabled ? (_) => _startRepeat(step) : null,
        onLongPressEnd: (_) => _endRepeat(),
        onLongPressCancel: _endRepeat,
        child: child,
      );

  ShinyHuntActions get _actions => ref.read(shinyHuntActionsProvider);

  void _run(Future<void> Function() action) =>
      unawaited(runHuntAction(context, action));

  /// Soma [delta] na caçada; com um valor digitado sendo gravado, em cima
  /// dele.
  Future<void> _add(int delta) async {
    final base = await (_committing ?? Future.value(widget.hunt));
    await _actions.add(base, delta);
  }

  /// Ganhou o foco: o número cru, todo selecionado, para digitar por cima.
  /// Perdeu: grava o que foi digitado, salvo com Esc, vazio ou igual.
  void _onCountFocus() {
    final hunt = widget.hunt;
    if (_countFocus.hasFocus) {
      _cancelled = false;
      final text = '${hunt.count}';
      _count.value = TextEditingValue(
        text: text,
        selection: TextSelection(baseOffset: 0, extentOffset: text.length),
      );
    } else {
      final typed = int.tryParse(_count.text);
      if (!_cancelled && typed != null && typed != hunt.count) {
        final saving = _actions.setCount(hunt, typed);
        _committing = saving;
        _run(() => saving);
      }
    }
    setState(() {});
  }

  void _cancelCount() {
    _cancelled = true;
    _countFocus.unfocus();
  }

  /// Corrige o tempo de uma caçada em horas (#205): o valor digitado
  /// substitui o acumulado. Só com o cronômetro parado.
  Future<void> _typeTime() async {
    final typed = await showDialog<Duration>(
      context: context,
      builder: (_) => _DurationDialog(widget.hunt.elapsed(_actions.now())),
    );
    if (typed != null) {
      _run(
        () => _actions.save(
          widget.hunt.copyWith(accumulatedSeconds: typed.inSeconds),
        ),
      );
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.huntDeleteQuestion),
        content: Text(
          context.l10n.huntDeleteMessage(
            widget.hunt.formRef?.displayName ?? 'Pokémon',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.huntDeleteAction),
          ),
        ],
      ),
    );
    if (ok ?? false) _run(() => _actions.delete(widget.hunt.id));
  }

  /// O número do cartão (#281). Em repouso, igual ao de antes ("1.234
  /// encontros"); tocado, vira o campo, com o número cru selecionado e a
  /// unidade no fim. O toque cai no próprio campo, e por isso o Safari do
  /// iPhone abre o teclado numérico, o que não fazia no diálogo.
  ///
  /// No modo foco ([big], #467), o número vai grande no centro e, a cada
  /// mudança, cresce um pouco e volta, com o "+1" subindo ao lado.
  Widget _countField(
    ThemeData theme,
    String countText,
    bool enabled, {
    bool big = false,
  }) {
    final editing = _countFocus.hasFocus;
    if (!editing && _count.text.isNotEmpty) _count.clear();
    final style =
        (big
                ? theme.textTheme.displayLarge?.copyWith(
                    fontSize: 96,
                    height: 1.1,
                  )
                : theme.textTheme.titleLarge)
            ?.copyWith(color: enabled ? theme.colorScheme.primary : null);
    // Em repouso, o campo fica vazio e o número aparece por cima, num texto
    // que diminui até caber ("12.345 encontros" ao lado do +1), em vez de
    // cortar; o toque passa por ele e cai no campo.
    return Stack(
      children: [
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _cancelCount,
          },
          child: _countInput(style, enabled: enabled, editing: editing),
        ),
        if (!editing)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: big
                      ? _bumped(Text(countText, style: style))
                      : Text(countText, style: style),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// O campo da contagem (#281).
  Widget _countInput(
    TextStyle? style, {
    required bool enabled,
    required bool editing,
  }) {
    return TextField(
      key: const ValueKey('hunt-count'),
      controller: _count,
      focusNode: _countFocus,
      enabled: enabled,
      textAlign: TextAlign.center,
      style: style,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      inputFormatters: editing
          ? [FilteringTextInputFormatter.digitsOnly]
          : const [],
      onTapOutside: (_) => _countFocus.unfocus(),
      decoration: InputDecoration(
        isDense: true,
        border: editing ? const UnderlineInputBorder() : InputBorder.none,
        suffixText: editing ? context.l10n.huntUnit(widget.hunt.unit) : null,
      ),
    );
  }

  /// O último número mostrado no modo foco e o quanto ele andou na última
  /// mudança: o sinal do toque (#467).
  int? _shown;
  int _delta = 0;

  /// Anota a mudança do número do modo foco.
  void _track(int value) {
    if (_shown != null && value != _shown) _delta = value - _shown!;
    _shown = value;
  }

  /// O número cresce 8% e volta a cada mudança; o "+1" (ou "−1") sobe ao
  /// lado e some. Cada valor novo recomeça a animação (a chave muda).
  Widget _bumped(Widget number) {
    final theme = Theme.of(context);
    final changed = _delta != 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        TweenAnimationBuilder<double>(
          key: ValueKey('bump-$_shown'),
          tween: Tween(begin: changed ? 1.08 : 1, end: 1),
          duration: const Duration(milliseconds: 180),
          builder: (_, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: number,
        ),
        if (changed)
          Positioned(
            right: -36,
            top: 0,
            child: TweenAnimationBuilder<double>(
              key: ValueKey('ghost-$_shown'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 600),
              builder: (_, t, child) => Opacity(
                opacity: 1 - t,
                child: Transform.translate(
                  offset: Offset(0, -24 * t),
                  child: child,
                ),
              ),
              child: Text(
                _delta > 0 ? '+$_delta' : '−${-_delta}',
                key: const ValueKey('hunt-count-ghost'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// +1 ou −1 tocado no modo foco: o tique curto do sistema (no iPhone; no
  /// navegador, nada) e a contagem.
  void _tap(int step) {
    unawaited(HapticFeedback.selectionClick());
    _run(() => _add(step));
  }

  /// O pé do modo foco (#467): o número (ou o tempo) grande no centro, com
  /// a unidade e a cadeia embaixo, e os botões largos perto do polegar.
  Widget _focusControls(
    ThemeData theme,
    ShinyHunt hunt, {
    required bool enabled,
    required bool chain,
    required String timeText,
  }) {
    final l10n = context.l10n;
    if (hunt.timed) {
      return Column(
        spacing: 16,
        children: [
          Expanded(
            child: Center(
              child: InkWell(
                key: const ValueKey('hunt-time'),
                borderRadius: BorderRadius.circular(16),
                onTap: enabled && !hunt.running ? _typeTime : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    if (hunt.running)
                      Container(
                        key: const ValueKey('hunt-recording'),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          timeText,
                          key: const ValueKey('hunt-timer'),
                          style: theme.textTheme.displayMedium,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            height: 96,
            child: hunt.running
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.errorContainer,
                      foregroundColor: theme.colorScheme.onErrorContainer,
                      textStyle: theme.textTheme.headlineSmall,
                    ),
                    onPressed: () => _run(() => _actions.toggleTimer(hunt)),
                    icon: const Icon(Icons.stop, size: 32),
                    label: Text(l10n.timerStop),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(
                      textStyle: theme.textTheme.headlineSmall,
                    ),
                    onPressed: enabled
                        ? () => _run(() => _actions.toggleTimer(hunt))
                        : null,
                    icon: const Icon(Icons.play_arrow, size: 32),
                    label: Text(l10n.timerStart),
                  ),
          ),
        ],
      );
    }
    final value = hunt.count + _pending;
    _track(value);
    return Column(
      spacing: 16,
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _countField(
                theme,
                l10n.huntCount(value, null),
                enabled,
                big: true,
              ),
              Text(
                [
                  // Com a cadeia ao lado, o número são os encontros: "chain ·
                  // cadeia 261" confundia (#469).
                  if (chain && hunt.unit == 'chains')
                    l10n.unitEncounters
                  else
                    l10n.huntUnit(hunt.unit),
                  if (chain) l10n.oddsChain(hunt.chain),
                ].join(' · '),
                key: const ValueKey('hunt-count-unit'),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Row(
          spacing: 14,
          children: [
            _repeating(
              -1,
              enabled: enabled,
              child: Tooltip(
                message: l10n.huntMinusOne,
                triggerMode: TooltipTriggerMode.manual,
                child: SizedBox.square(
                  dimension: 64,
                  child: IconButton.outlined(
                    onPressed: enabled ? () => _tap(-1) : null,
                    icon: const Icon(Icons.remove, size: 28),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SizedBox(
                height: 96,
                child: _repeating(
                  1,
                  enabled: enabled,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      textStyle: theme.textTheme.headlineMedium,
                    ),
                    onPressed: enabled ? () => _tap(1) : null,
                    icon: const Icon(Icons.add, size: 32),
                    label: const Text('1'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// O nome e o jogo abrem o modo foco (#465); no próprio modo foco e na
  /// caçada pausada, não.
  Widget _openingFocus(ShinyHunt hunt, {required Widget child}) =>
      widget.focus || hunt.paused
      ? child
      : InkWell(
          key: const ValueKey('hunt-open-focus'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => unawaited(openHuntFocus(context, hunt)),
          child: child,
        );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hunt = widget.hunt;
    final format = MaterialLocalizations.of(context).formatCompactDate;
    final now = _actions.now();
    final save = (ref.watch(savesProvider).value ?? const [])
        .where((s) => s.id == hunt.save)
        .firstOrNull;
    final method = ref
        .watch(shinyMethodsProvider)(null)
        .where((m) => m.id == hunt.method)
        .firstOrNull;
    final start = hunt.startedAt;
    final since = start == null
        ? context.l10n.huntNoStart
        : context.l10n.huntSince(
            format(start),
            context.l10n.huntDuration(start, now),
          );
    final countText = hunt.timed
        ? timerLabel(hunt.elapsed(now))
        : '${context.l10n.huntCount(hunt.count + _pending, null)} '
              '${context.l10n.huntUnit(hunt.unit)}';
    final enabled = !widget.locked;
    final odds = ref.watch(huntOddsProvider)(hunt);
    // No modo foco, sem a moldura do cartão: a tela inteira é dele.
    return Card.outlined(
      key: ValueKey('hunt-card-${hunt.id}'),
      margin: widget.focus ? EdgeInsets.zero : null,
      color: widget.focus ? Colors.transparent : null,
      shape: widget.focus ? const RoundedRectangleBorder() : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 12,
              children: [
                // Tocar compara o shiny com o normal (#381).
                ShinyCompareButton(
                  form: hunt.formRef,
                  size: widget.focus ? 56 : 48,
                ),
                Expanded(
                  child: _openingFocus(
                    hunt,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            Flexible(
                              child: Text(
                                hunt.formRef?.displayName ?? '',
                                style: widget.focus
                                    ? theme.textTheme.titleLarge
                                    : theme.textTheme.titleMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const ShinyIcon(size: 14),
                          ],
                        ),
                        // Caçada de uma pré-evolução (#315): o objetivo.
                        if (hunt.goalRef case final goal?)
                          Row(
                            spacing: 2,
                            children: [
                              Icon(
                                Icons.subdirectory_arrow_right,
                                size: 16,
                                color: theme.colorScheme.primary,
                              ),
                              Flexible(
                                child: Text(
                                  context.l10n.huntGoal(goal.displayName),
                                  key: const ValueKey('hunt-goal'),
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        Row(
                          spacing: 6,
                          children: [
                            if (save?.trainer.version case final v?)
                              GameIcon(v, size: 18),
                            Flexible(
                              child: Text(
                                [
                                  ?save?.game,
                                  if (method != null)
                                    context.catalogText(
                                      method.label,
                                      method.labels,
                                    ),
                                ].join(' · '),
                                style: theme.textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (save?.hasShinyCharm ?? false)
                              const ShinyCharmIcon(size: 16),
                            // O corte do HOME (#222): a caçada segue igual.
                            if (ref.watch(homeCutoffProvider)(
                                  save?.trainer.version,
                                )
                                case final cutoff?)
                              HomeTag(cutoff),
                          ],
                        ),
                        Text(
                          hunt.paused && hunt.pausedAt != null
                              ? context.l10n.huntPausedOn(
                                  since,
                                  format(hunt.pausedAt!),
                                )
                              : since,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!hunt.paused)
                  PopupMenuButton<String>(
                    tooltip: context.l10n.moreActions,
                    onSelected: (action) => switch (action) {
                      'focus' => unawaited(openHuntFocus(context, hunt)),
                      'found' => unawaited(finishHunt(context, hunt)),
                      'edit' => unawaited(
                        showHuntSheet(context, editing: hunt),
                      ),
                      _ => _run(() => _actions.pause(hunt)),
                    },
                    itemBuilder: (_) => [
                      if (!widget.focus)
                        PopupMenuItem(
                          value: 'focus',
                          child: ListTile(
                            leading: const Icon(Icons.fullscreen),
                            title: Text(context.l10n.huntFocusMode),
                          ),
                        ),
                      PopupMenuItem(
                        value: 'found',
                        child: ListTile(
                          leading: const ShinyIcon(size: 22),
                          title: Text(context.l10n.huntFound),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: const Icon(Icons.edit),
                          title: Text(context.l10n.edit),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'pause',
                        child: ListTile(
                          leading: const Icon(Icons.pause),
                          title: Text(context.l10n.huntPause),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (odds != null && !hunt.paused)
              HuntOddsPanel(
                hunt: hunt,
                odds: odds,
                save: save,
                compact: widget.focus,
                onBreak: enabled && hunt.chain > 0
                    ? () => _run(() => _actions.breakChain(hunt))
                    : null,
              ),
            ?widget.below,
            if (widget.focus && !hunt.paused)
              Expanded(
                child: _focusControls(
                  theme,
                  hunt,
                  enabled: enabled,
                  chain: odds?.rule.hasChain ?? false,
                  timeText: countText,
                ),
              )
            else
              // As ações no pé do cartão: lado a lado, os cards da fileira
              // têm a altura do mais alto, e as ações ficam alinhadas (#397).
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: hunt.paused
                      ? Row(
                          spacing: 8,
                          children: [
                            Expanded(child: Text(countText)),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: theme.colorScheme.error,
                              ),
                              onPressed: _delete,
                              icon: const Icon(Icons.delete),
                              label: Text(context.l10n.huntDeleteAction),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _run(() => _actions.resume(hunt)),
                              icon: const Icon(Icons.play_arrow),
                              label: Text(context.l10n.huntResume),
                            ),
                          ],
                        )
                      : hunt.timed
                      ? Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              // Tocar no tempo corrige o acumulado; com o relógio
                              // rodando, não (ele andaria enquanto você digita).
                              child: InkWell(
                                key: const ValueKey('hunt-time'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: enabled && !hunt.running
                                    ? _typeTime
                                    : null,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  spacing: 8,
                                  children: [
                                    // O ponto vermelho: o relógio está contando.
                                    if (hunt.running)
                                      Container(
                                        key: const ValueKey('hunt-recording'),
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: theme.colorScheme.error,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          countText,
                                          key: const ValueKey('hunt-timer'),
                                          style: theme.textTheme.headlineMedium,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 112,
                              height: 64,
                              // Parar em vermelho-claro, como um "gravando"; no tonal
                              // índigo, não parecia um botão de parar.
                              child: hunt.running
                                  ? FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            theme.colorScheme.errorContainer,
                                        foregroundColor:
                                            theme.colorScheme.onErrorContainer,
                                      ),
                                      onPressed: () => _run(
                                        () => _actions.toggleTimer(hunt),
                                      ),
                                      icon: const Icon(Icons.stop),
                                      label: Text(context.l10n.timerStop),
                                    )
                                  : FilledButton.icon(
                                      onPressed: enabled
                                          ? () => _run(
                                              () => _actions.toggleTimer(hunt),
                                            )
                                          : null,
                                      icon: const Icon(Icons.play_arrow),
                                      label: Text(context.l10n.timerStart),
                                    ),
                            ),
                          ],
                        )
                      : Row(
                          spacing: 8,
                          children: [
                            _repeating(
                              -1,
                              enabled: enabled,
                              // O tooltip abriria no segurar e tomaria o gesto: no
                              // toque, só o mouse o mostra.
                              child: Tooltip(
                                message: context.l10n.huntMinusOne,
                                triggerMode: TooltipTriggerMode.manual,
                                child: IconButton.outlined(
                                  onPressed: enabled
                                      ? () => _run(() => _add(-1))
                                      : null,
                                  icon: const Icon(Icons.remove),
                                ),
                              ),
                            ),
                            Expanded(
                              child: _countField(theme, countText, enabled),
                            ),
                            SizedBox(
                              width: 112,
                              height: 64,
                              child: _repeating(
                                1,
                                enabled: enabled,
                                child: FilledButton.icon(
                                  onPressed: enabled
                                      ? () => _run(() => _add(1))
                                      : null,
                                  icon: const Icon(Icons.add),
                                  label: const Text('1'),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Horas e minutos de uma caçada em horas (#205).
class _DurationDialog extends StatefulWidget {
  const _DurationDialog(this.elapsed);

  final Duration elapsed;

  @override
  State<_DurationDialog> createState() => _DurationDialogState();
}

class _DurationDialogState extends State<_DurationDialog> {
  /// As horas já selecionadas, para digitar por cima (#281).
  late final _hours = TextEditingController.fromValue(
    TextEditingValue(
      text: '${widget.elapsed.inHours}',
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: '${widget.elapsed.inHours}'.length,
      ),
    ),
  );
  late final _minutes = TextEditingController(
    text: '${widget.elapsed.inMinutes % 60}',
  );

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  void _confirm() => Navigator.of(context).pop(
    Duration(
      hours: int.tryParse(_hours.text) ?? 0,
      minutes: int.tryParse(_minutes.text) ?? 0,
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.huntTimeTitle),
    content: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        SizedBox(
          width: 88,
          child: TextField(
            key: const ValueKey('hunt-hours-input'),
            controller: _hours,
            autofocus: true,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _confirm(),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: context.l10n.hoursLabel),
          ),
        ),
        SizedBox(
          width: 72,
          child: TextField(
            key: const ValueKey('hunt-minutes-input'),
            controller: _minutes,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _confirm(),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            decoration: InputDecoration(labelText: context.l10n.minutesLabel),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.cancel),
      ),
      FilledButton(onPressed: _confirm, child: Text(context.l10n.ok)),
    ],
  );
}

/// As odds no cartão (#221): a chance do próximo encontro, por que (Charm,
/// cadeia, a nota da regra), a cadeia com o "Quebrou" e a barra da chance
/// acumulada com o múltiplo. Em horas, só as odds.
class HuntOddsPanel extends StatelessWidget {
  const HuntOddsPanel({
    required this.hunt,
    required this.odds,
    this.save,
    this.onBreak,
    this.compact = false,
    super.key,
  });

  final ShinyHunt hunt;
  final HuntOdds odds;
  final Save? save;
  final VoidCallback? onBreak;

  /// No modo foco (#467): o "Quebrou" na linha da chance, sem a linha da
  /// cadeia (o número grande já mostra a cadeia).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (:rule, :hasCharm) = odds;
    final chance = hunt.chance(rule, hasCharm: hasCharm);
    final charmOn = rule.charmApplies(hunt.form, hasCharm: hasCharm);
    final l10n = context.l10n;
    final why = [
      if (rule.hasChain && hunt.chain > 0) l10n.oddsChain(hunt.chain),
      if (rule.modifiers.any((m) => m.isNumber))
        for (final m in rule.modifiers)
          if (m.isNumber)
            '${context.catalogText(m.label, m.labels)} ${hunt.modifiers[m.id] ?? m.min ?? 0}',
      if (charmOn)
        l10n.oddsCharmFromSave
      else if (hasCharm && rule.charmCounts)
        l10n.oddsCharmNotForEncounter
      else if (hasCharm)
        l10n.oddsCharmNotForMethod,
      if (hunt.timed) l10n.oddsTimed,
    ];
    final miss = hunt.missChance(rule, hasCharm: hasCharm);
    final percent = ((1 - miss) * 100).round();
    final multiple = hunt.multiple(rule, hasCharm: hasCharm);
    final number = NumberFormat.decimalPattern(l10n.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              chance > 0
                  ? oddsLabel(chance, l10n.localeName)
                  : l10n.oddsCantBeShiny,
              key: const ValueKey('hunt-odds'),
              style: theme.textTheme.titleLarge?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (why.isNotEmpty)
              Expanded(
                child: Text(why.join(' · '), style: theme.textTheme.bodySmall),
              ),
            if (compact && rule.hasChain && !hunt.timed)
              OutlinedButton(onPressed: onBreak, child: Text(l10n.chainBroke)),
          ],
        ),
        if (!compact && rule.hasChain && !hunt.timed)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: l10n.chainCurrent),
                      TextSpan(
                        text: '${hunt.chain}',
                        style: theme.textTheme.titleMedium,
                      ),
                      TextSpan(
                        text:
                            '\n${l10n.chainSummary(hunt.bestChain, number.format(hunt.count))}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              OutlinedButton(onPressed: onBreak, child: Text(l10n.chainBroke)),
            ],
          ),
        if (!hunt.timed && hunt.count > 0) ...[
          LinearProgressIndicator(
            key: const ValueKey('hunt-odds-progress'),
            value: 1 - miss,
            borderRadius: BorderRadius.circular(4),
          ),
          Text(
            '${l10n.oddsProgress(percent, NumberFormat('0.0', l10n.localeName).format(multiple))}'
            '${hunt.estimated ? l10n.oddsEstimated : ''}',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
