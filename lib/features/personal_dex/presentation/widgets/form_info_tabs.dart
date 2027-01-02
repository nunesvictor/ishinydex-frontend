import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/features/hunt_guide/presentation/how_to_hunt_tab.dart';
import 'package:ishinydex/features/moves/presentation/moves_tab.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/base_stats_chart.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/species_info.dart';
import 'package:ishinydex/features/personal_dex/presentation/widgets/type_matchups.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// As abas de [FormInfoTabs].
enum FormInfoTab { summary, species, moves, hunt }

/// As abas dos detalhes (slot, espécime e ficha da forma): o resumo
/// ("Espécime", ou "Forma" sem espécime), os dados da espécie e os golpes
/// (#36) e o "Como caçar" (#476). Com abas, a altura é a da maior delas, e não a soma de tudo.
///
/// O resumo junta o que era a aba Status, como na tela de resumo dos jogos:
/// [header] (tipos, habilidades e chips), o cartão "Status base" com o
/// hexágono compacto (e a [nature], se houver), os [fields] e o [footer].
class FormInfoTabs extends ConsumerStatefulWidget {
  const FormInfoTabs({
    required this.formId,
    this.summaryLabel,
    this.header,
    this.fields,
    this.footer,
    this.nature,
    this.dexId,
    this.onOpenSlot,
    this.onOpenForm,
    this.initialTab = FormInfoTab.summary,
    this.gameHint,
    super.key,
  });

  final int formId;

  /// O jogo do espécime (o do save onde está ou o do OT), para a aba Golpes
  /// abrir nele; `null` sem espécime.
  final String? gameHint;

  /// "Forma" num slot faltante ou na ficha da forma (não há espécime).
  final String? summaryLabel;

  /// Partes do resumo (ver a classe); todas opcionais.
  final Widget? header;
  final Widget? fields;
  final Widget? footer;

  /// Natureza do espécime (valor da API), para o hexágono dos status;
  /// `null` sem espécime.
  final String? nature;

  /// Ver [SpeciesInfo].
  final int? dexId;
  final ValueChanged<Slot>? onOpenSlot;
  final ValueChanged<FormRef>? onOpenForm;

  /// A aba ao abrir, ex.: Espécie a partir dos ícones de jogo do Faltam
  /// (#276).
  final FormInfoTab initialTab;

  @override
  ConsumerState<FormInfoTabs> createState() => _FormInfoTabsState();
}

class _FormInfoTabsState extends ConsumerState<FormInfoTabs> {
  late FormInfoTab _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      SegmentedButton<FormInfoTab>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: FormInfoTab.summary,
            label: Text(widget.summaryLabel ?? context.l10n.summarySpecimen),
          ),
          ButtonSegment(
            value: FormInfoTab.species,
            label: Text(context.l10n.tabSpecies),
          ),
          ButtonSegment(
            value: FormInfoTab.moves,
            label: Text(context.l10n.tabMoves),
          ),
          // Como caçar (#476).
          ButtonSegment(
            value: FormInfoTab.hunt,
            label: Text(context.l10n.tabHunt),
          ),
        ],
        selected: {_tab},
        onSelectionChanged: (selected) =>
            setState(() => _tab = selected.single),
      ),
      switch (_tab) {
        FormInfoTab.summary => _summary(),
        FormInfoTab.species => _withForm(
          (form) => SpeciesInfo(
            form: form,
            dexId: widget.dexId,
            onOpenSlot: widget.onOpenSlot,
            onOpenForm: widget.onOpenForm,
            // Forças e fraquezas pelos tipos da forma (#230), entre "Na
            // pokédex de" e os dados da espécie (#274). Ficam aqui, e não no
            // Resumo, para o detalhe do espécime continuar cabendo sem rolar
            // no iPhone (#207).
            beforeFacts: TypeMatchupsCard(
              types: [
                for (final t in [
                  ...form.types,
                ]..sort((a, b) => a.slot.compareTo(b.slot)))
                  t.type,
              ],
            ),
          ),
        ),
        FormInfoTab.moves => MovesTab(
          formId: widget.formId,
          gameHint: widget.gameHint,
        ),
        FormInfoTab.hunt => HowToHuntTab(
          formId: widget.formId,
          gameHint: widget.gameHint,
        ),
      },
    ],
  );

  Widget _summary() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      ?widget.header,
      ?widget.fields,
      _withForm((form) => StatsCard(stats: form.stats, nature: _nature())),
      ?widget.footer,
    ],
  );

  /// A natureza entre as opções da API (com os stats que ela muda).
  Choice? _nature() {
    final value = widget.nature;
    if (value == null) return null;
    final natures = ref.watch(specimenOptionsProvider).value?.nature;
    return natures?.where((n) => n.value == value).firstOrNull;
  }

  /// O detalhe da forma (`GET /forms/{id}/`), com carregamento e erro
  /// contidos na aba.
  Widget _withForm(Widget Function(FormDetail form) builder) =>
      switch (ref.watch(formDetailProvider(widget.formId))) {
        AsyncData(:final value) => builder(value),
        AsyncError() => Column(
          children: [
            Text(
              context.l10n.formDetailsError,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () =>
                  ref.invalidate(formDetailProvider(widget.formId)),
              child: Text(context.l10n.tryAgain),
            ),
          ],
        ),
        _ => const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(),
        ),
      };
}

/// O cartão "Status base": o hexágono, a natureza (se houver), o total e o
/// EV que o Pokémon dá.
class StatsCard extends StatelessWidget {
  const StatsCard({required this.stats, this.nature, super.key});

  final List<FormStat> stats;
  final Choice? nature;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text(context.l10n.baseStats, style: theme.textTheme.titleSmall),
            BaseStatsChart(stats: stats, nature: nature, compact: true),
          ],
        ),
      ),
    );
  }
}
