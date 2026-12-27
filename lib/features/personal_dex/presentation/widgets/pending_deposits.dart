import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/widgets/mark_icons.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Os caçados sem depósito (#475): um shiny nos Espécimes, fora de qualquer
/// box, cuja casa no dex ainda falta o shiny (vazia ou com o normal). Por
/// padrão, ficam fora da Faltam; este arquivo tem o aviso no topo dela, a
/// folha para depositá-los, o botão do item (com a opção ligada) e a oferta
/// no "Encontrei!".

/// O aviso de troca, pelo que está na casa (#488): o normal ou o shiny
/// volta aos Espécimes; casa vazia, nada.
String? pendingReplaceNote(BuildContext context, Slot slot) =>
    switch (slot.specimen) {
      null => null,
      SpecimenSummary(isShiny: true) => context.l10n.pendingReplacesShiny,
      _ => context.l10n.pendingReplaces,
    };

/// Onde fica a casa: "HOME 3 · linha 2, coluna 4".
String pendingPlace(BuildContext context, Slot slot) =>
    context.l10n.slotPosition(slot.box.name, slot.row + 1, slot.col + 1);

/// Deposita e avisa; a falha vira mensagem. Na folha, um de cada vez não
/// avisa ([notify]): a linha some, e o aviso cobriria o botão de baixo.
Future<bool> _run(
  BuildContext context,
  WidgetRef ref,
  List<PendingDeposit> pending, {
  bool notify = true,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  try {
    await ref.read(slotActionsProvider).depositPending(pending);
    if (!notify) return true;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.pendingDeposited(pending.length))),
      );
    return true;
  } on AppFailure catch (failure) {
    if (context.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.failureText(failure))));
    }
    return false;
  }
}

/// O aviso no topo da Faltam: quantos esperam depósito, quais e o botão
/// que abre a folha. Sem nenhum, nada.
class PendingBanner extends ConsumerWidget {
  const PendingBanner({
    required this.dexId,
    this.query = const HuntQuery(),
    super.key,
  });

  final int dexId;

  /// Os motivos da Faltam: dizem o que um shiny livre resolve (#488).
  final HuntQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending =
        ref
            .watch(pendingDepositsProvider((dexId: dexId, query: query)))
            .value ??
        const <PendingDeposit>[];
    if (pending.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final names = [for (final p in pending) p.slot.form?.displayName ?? '']
        .join(', ');
    return Padding(
      key: const ValueKey('pending-banner'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            spacing: 10,
            children: [
              _Sprites(pending: pending),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.pendingBanner(pending.length),
                      style: theme.textTheme.titleSmall,
                      // Num celular estreito, a contagem quebra a linha em
                      // vez de sumir nas reticências.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      names,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: () =>
                    unawaited(showPendingDepositsSheet(context, dexId, query)),
                child: Text(context.l10n.depositAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Até dois sprites sobrepostos.
class _Sprites extends StatelessWidget {
  const _Sprites({required this.pending});

  final List<PendingDeposit> pending;

  @override
  Widget build(BuildContext context) {
    final shown = pending.take(2).toList();
    return SizedBox(
      width: 32 + 22.0 * (shown.length - 1),
      height: 32,
      child: Stack(
        children: [
          for (final (i, p) in shown.indexed)
            Positioned(
              left: 22.0 * i,
              child: PokemonSprite(
                url: p.slot.form?.spriteFor(shiny: true),
                size: 32,
              ),
            ),
        ],
      ),
    );
  }
}

/// A folha "Esperando depósito": cada caçado, a casa de destino e o botão;
/// embaixo, "Depositar os N".
Future<void> showPendingDepositsSheet(
  BuildContext context,
  int dexId, [
  HuntQuery query = const HuntQuery(),
]) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => PendingDepositsSheet(dexId: dexId, query: query),
);

class PendingDepositsSheet extends ConsumerWidget {
  const PendingDepositsSheet({
    required this.dexId,
    this.query = const HuntQuery(),
    super.key,
  });

  final int dexId;
  final HuntQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final pending =
        ref
            .watch(pendingDepositsProvider((dexId: dexId, query: query)))
            .value ??
        const <PendingDeposit>[];
    return SingleChildScrollView(
      key: const ValueKey('pending-sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Text(l10n.pendingSheetTitle, style: theme.textTheme.headlineSmall),
          if (pending.firstOrNull case final first?)
            Text(
              l10n.pendingSheetHint(first.dexName),
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
          for (final p in pending)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                spacing: 12,
                children: [
                  PokemonSprite(
                    url: p.slot.form?.spriteFor(shiny: true),
                    size: 48,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          p.slot.form?.displayName ?? '',
                          style: theme.textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          pendingPlace(context, p.slot),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (pendingReplaceNote(context, p.slot)
                            case final note?)
                          Text(
                            note,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.tertiary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    key: ValueKey('pending-deposit-${p.slot.id}'),
                    onPressed: () =>
                        unawaited(_run(context, ref, [p], notify: false)),
                    child: Text(l10n.depositAction),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          if (pending.isNotEmpty)
            FilledButton(
              onPressed: () async {
                final navigator = Navigator.of(context);
                if (await _run(context, ref, pending)) navigator.pop();
              },
              child: Text(l10n.pendingDepositAll(pending.length)),
            ),
        ],
      ),
    );
  }
}

/// Com "Mostrar os caçados sem depósito" ligado: o botão do item, no lugar
/// do de caçar. Deposita o shiny livre na casa do item.
class PendingDepositButton extends ConsumerWidget {
  const PendingDepositButton({
    required this.dexId,
    required this.slot,
    this.query = const HuntQuery(),
    super.key,
  });

  final int dexId;
  final HuntQuery query;
  final Slot slot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending =
        (ref
                    .watch(
                      pendingDepositsProvider((dexId: dexId, query: query)),
                    )
                    .value ??
                const [])
            .where((p) => p.slot.id == slot.id)
            .firstOrNull;
    return OutlinedButton(
      key: ValueKey('pending-deposit-${slot.id}'),
      onPressed: pending == null
          ? null
          : () => unawaited(_run(context, ref, [pending])),
      child: Text(context.l10n.depositAction),
    );
  }
}

/// A marca do item com a opção ligada: "✦ Caçado · falta depositar".
class PendingTag extends StatelessWidget {
  const PendingTag({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            const ShinyIcon(size: 12),
            Flexible(
              child: Text(
                context.l10n.pendingTag,
                key: const ValueKey('pending-tag'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// No "Encontrei!" (#475): "Depositar agora?", com as casas da forma nos
/// shiny dex que faltam o shiny. Com mais de uma, escolhe-se o dex; vem
/// marcado o da aba Caçadas (o último escolhido lá). Depois,
/// "Depositado" com Desfazer. Sem casa, nada.
class HuntDepositOffer extends ConsumerStatefulWidget {
  const HuntDepositOffer({required this.specimenId, super.key});

  final int specimenId;

  @override
  ConsumerState<HuntDepositOffer> createState() => _HuntDepositOfferState();
}

class _HuntDepositOfferState extends ConsumerState<HuntDepositOffer> {
  int? _picked;
  int? _preferred;
  List<PendingDeposit> _targets = const [];

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(lastDexStorageProvider).readHunts().then((id) {
        if (mounted) setState(() => _preferred = id);
      }),
    );
  }

  ({PendingDeposit target, Slot updated})? _done;
  bool _busy = false;

  Future<void> _deposit(PendingDeposit target) async {
    setState(() => _busy = true);
    try {
      final updated = await ref
          .read(slotActionsProvider)
          .deposit(target.slot, specimenId: target.specimenId);
      if (mounted) setState(() => _done = (target: target, updated: updated));
    } on AppFailure catch (failure) {
      if (mounted) _fail(failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    final done = _done!;
    setState(() => _busy = true);
    try {
      await ref
          .read(slotActionsProvider)
          .undoDeposit(done.target.slot, done.updated);
      if (mounted) setState(() => _done = null);
    } on AppFailure catch (failure) {
      if (mounted) _fail(failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fail(AppFailure failure) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.failureText(failure))));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Depois de depositar, a lista de casas fica vazia: guarda a de antes.
    if (_done == null) {
      _targets =
          ref.watch(depositTargetsProvider(widget.specimenId)).value ??
          _targets;
    }
    final targets = _targets;
    if (targets.isEmpty) return const SizedBox.shrink();
    final done = _done;
    final picked =
        targets.where((t) => t.slot.personalDex == _picked).firstOrNull ??
        targets.where((t) => t.slot.personalDex == _preferred).firstOrNull ??
        targets.first;
    String where(PendingDeposit t) => targets.length > 1
        ? pendingPlace(context, t.slot)
        : '${t.dexName} · ${pendingPlace(context, t.slot)}';
    return Material(
      key: const ValueKey('hunt-deposit-offer'),
      color: theme.colorScheme.tertiaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: done != null
            ? Row(
                spacing: 10,
                children: [
                  Icon(Icons.check, color: theme.colorScheme.primary),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.depositedTitle,
                          style: theme.textTheme.titleSmall,
                        ),
                        Text(
                          '${done.target.dexName} · '
                          '${pendingPlace(context, done.target.slot)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => unawaited(_undo()),
                    child: Text(l10n.undo),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text(l10n.depositNowTitle, style: theme.textTheme.titleSmall),
                  if (targets.length == 1)
                    _Place(text: where(picked), slot: picked.slot)
                  else
                    RadioGroup<int>(
                      groupValue: picked.slot.personalDex,
                      onChanged: (dex) => setState(() => _picked = dex),
                      child: Column(
                        children: [
                          for (final t in targets)
                            RadioListTile<int>(
                              key: ValueKey(
                                'deposit-dex-${t.slot.personalDex}',
                              ),
                              value: t.slot.personalDex!,
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(t.dexName),
                              subtitle: _Place(text: where(t), slot: t.slot),
                            ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_deposit(picked)),
                      child: Text(l10n.depositAction),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A casa e, se ela está ocupada, o aviso de que o que está lá volta aos
/// Espécimes.
class _Place extends StatelessWidget {
  const _Place({required this.text, required this.slot});

  final String text;
  final Slot slot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: theme.textTheme.bodySmall),
        if (pendingReplaceNote(context, slot) case final note?)
          Text(
            note,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.tertiary,
            ),
          ),
      ],
    );
  }
}
