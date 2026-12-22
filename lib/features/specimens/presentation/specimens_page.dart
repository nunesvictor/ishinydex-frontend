import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ishinydex/core/l10n/l10n.dart';
import 'package:ishinydex/core/network/app_failure.dart';
import 'package:ishinydex/core/responsive/adaptive_shell.dart';
import 'package:ishinydex/core/responsive/breakpoints.dart';
import 'package:ishinydex/core/router/app_router.dart';
import 'package:ishinydex/core/theme/version_colors.dart';
import 'package:ishinydex/core/utils/format.dart';
import 'package:ishinydex/core/widgets/async_views.dart';
import 'package:ishinydex/core/widgets/chip_icons.dart';
import 'package:ishinydex/core/widgets/confirm_dialog.dart';
import 'package:ishinydex/core/widgets/game_icon.dart';
import 'package:ishinydex/core/widgets/mark_icons.dart';
import 'package:ishinydex/core/widgets/menu_chip.dart';
import 'package:ishinydex/core/widgets/pokemon_sprite.dart';
import 'package:ishinydex/core/widgets/search_field.dart';
import 'package:ishinydex/core/widgets/success_icon.dart';
import 'package:ishinydex/features/personal_dex/personal_dex_providers.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';
import 'package:ishinydex/features/specimens/presentation/location_flow.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_detail.dart';
import 'package:ishinydex/features/specimens/presentation/specimen_form_page.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/bulk_edit_sheet.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/form_picker.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/game_picker.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/specimen_filters.dart';
import 'package:ishinydex/features/specimens/presentation/widgets/specimen_headline.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Inventário: todos os specimens, com busca e filtros.
///
/// - compacto: lista; tocar abre o detalhe em tela própria
/// - médio/expandido: lista | detalhe do specimen selecionado
/// - toque longo: modo de seleção para editar em lote (tocar marca e
///   desmarca; a AppBar mostra as ações do lote). A seleção sobrevive à
///   busca e aos filtros, para montar o lote em várias buscas; o chip
///   "Só selecionados" lista só os marcados.
class SpecimensPage extends ConsumerStatefulWidget {
  const SpecimensPage({super.key});

  @override
  ConsumerState<SpecimensPage> createState() => _SpecimensPageState();
}

/// Ações do menu "Ações da seleção" (modo de seleção).
enum _BulkAction { send, bringBack, release }

class _SpecimensPageState extends ConsumerState<SpecimensPage> {
  SpecimenQuery _query = emptySpecimenQuery;
  int? _selectedId;
  Timer? _debounce;

  /// Texto da busca; o estado da tela guarda o controller para o "x" poder
  /// limpar o campo.
  final _search = TextEditingController();

  /// Marcados para a edição em lote; vazio = fora do modo de seleção.
  Set<int> _checked = {};

  /// Chip "Só selecionados": a lista mostra só os marcados.
  bool _onlySelected = false;

  bool get _selecting => _checked.isNotEmpty;

  /// O que a lista mostra: a consulta da barra, ou só os marcados (na mesma
  /// ordem escolhida).
  SpecimenQuery get _listQuery => _onlySelected
      ? SpecimenQuery(ids: [..._checked]..sort(), ordering: _query.ordering)
      : _query;

  /// Mudar a busca ou um filtro mantém a seleção (o lote pode juntar
  /// resultados de várias buscas) e volta da visão "Só selecionados".
  void _setQuery(SpecimenQuery query) => setState(() {
    _query = query;
    _onlySelected = false;
  });

  /// Troca a seleção; sem nenhum marcado, sai do modo de seleção.
  void _setChecked(Set<int> checked) => setState(() {
    _checked = checked;
    if (checked.isEmpty) _onlySelected = false;
  });

  void _toggle(Specimen specimen) => _setChecked(
    _checked.contains(specimen.id)
        ? ({..._checked}..remove(specimen.id))
        : {..._checked, specimen.id},
  );

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Espera o usuário parar de digitar antes de consultar a API.
  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _setQuery(_query.copyWith(search: text.trim())),
    );
  }

  /// Enter: busca na hora, sem esperar o debounce.
  void _submitSearch(String text) {
    _debounce?.cancel();
    _setQuery(_query.copyWith(search: text.trim()));
  }

  /// O "x" do campo: apaga o texto e busca na hora, sem esperar o debounce.
  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _setQuery(_query.copyWith(search: ''));
  }

  @override
  Widget build(BuildContext context) {
    final size = WindowSize.of(context);
    final list = Column(
      children: [
        _Filters(
          query: _query,
          searchController: _search,
          onSearchChanged: _onSearchChanged,
          onSearchSubmitted: _submitSearch,
          onSearchCleared: _clearSearch,
          onChanged: _setQuery,
          selectedCount: _checked.length,
          onlySelected: _onlySelected,
          onOnlySelectedChanged: (on) => setState(() => _onlySelected = on),
        ),
        Expanded(
          child: SpecimenList(
            query: _listQuery,
            selectedId: size.isCompact ? null : _selectedId,
            checkedIds: _selecting ? _checked : null,
            onLongPress: _toggle,
            onTap: (specimen) => _selecting
                ? _toggle(specimen)
                : size.isCompact
                ? context.go(Routes.specimen(specimen.id))
                : setState(() => _selectedId = specimen.id),
          ),
        ),
      ],
    );
    final selected = _selectedId;
    return Scaffold(
      appBar: _selecting
          ? AppBar(
              leading: IconButton(
                tooltip: context.l10n.cancelSelection,
                onPressed: () => _setChecked({}),
                icon: const Icon(Icons.close),
              ),
              title: _SelectionTitle(
                checked: _checked,
                // Na visão "Só selecionados", todos estão na lista.
                query: _onlySelected ? null : _query,
              ),
              actions: [
                IconButton(
                  tooltip: context.l10n.selectAllResults,
                  onPressed: _selectAll,
                  icon: const Icon(Icons.select_all),
                ),
                IconButton(
                  tooltip: context.l10n.bulkEdit,
                  onPressed: _bulkEdit,
                  icon: const Icon(Icons.edit_note),
                ),
                // Menos usadas: no menu, para caber no celular.
                PopupMenuButton<_BulkAction>(
                  tooltip: context.l10n.selectionActions,
                  onSelected: (action) => switch (action) {
                    _BulkAction.send => _bulkMove(toHome: false),
                    _BulkAction.bringBack => _bulkMove(toHome: true),
                    _BulkAction.release => _bulkRelease(),
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _BulkAction.send,
                      child: ListTile(
                        leading: const Icon(Icons.flight_takeoff),
                        title: Text(context.l10n.sendToGame),
                      ),
                    ),
                    PopupMenuItem(
                      value: _BulkAction.bringBack,
                      child: ListTile(
                        leading: const Icon(Icons.flight_land),
                        title: Text(context.l10n.bringBackToHome),
                      ),
                    ),
                    PopupMenuItem(
                      value: _BulkAction.release,
                      child: ListTile(
                        leading: const Icon(Icons.delete_sweep_outlined),
                        title: Text(context.l10n.bulkRelease),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : AppBar(
              title: Text(context.l10n.navSpecimens),
              actions: [
                IconButton(
                  tooltip: context.l10n.awayFromHome,
                  onPressed: () => context.go(Routes.away),
                  icon: const Icon(Icons.flight_takeoff),
                ),
                const SettingsButton(),
              ],
            ),
      // Nas telas maiores, o botão fica embaixo da lista (à esquerda): à
      // direita ele cobriria a barra de ações do detalhe.
      floatingActionButtonLocation: size.isCompact
          ? FloatingActionButtonLocation.endFloat
          : FloatingActionButtonLocation.startFloat,
      floatingActionButton: _selecting
          ? null
          : FloatingActionButton.extended(
              // As abas ficam vivas juntas: cada botão precisa da sua hero
              // tag.
              heroTag: 'new-specimen',
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: Text(context.l10n.newSpecimen),
            ),
      body: size.isCompact
          ? list
          : Row(
              children: [
                SizedBox(width: size.isExpanded ? 440 : 340, child: list),
                const VerticalDivider(width: 1),
                Expanded(
                  child: selected == null
                      ? Center(child: Text(context.l10n.selectSpecimen))
                      : SpecimenDetailView(
                          key: ValueKey(selected),
                          specimenId: selected,
                          onReleased: () => setState(() => _selectedId = null),
                        ),
                ),
              ],
            ),
    );
  }

  void _showMessage(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  /// Soma à seleção todos os resultados do filtro, inclusive as páginas não
  /// carregadas.
  Future<void> _selectAll() async {
    try {
      final ids = await ref
          .read(specimenRepositoryProvider)
          .fetchSpecimenIds(_listQuery);
      if (mounted) _setChecked({..._checked, ...ids});
    } on AppFailure catch (failure) {
      if (mounted) _showMessage(context.failureText(failure));
    }
  }

  Future<void> _bulkEdit() async {
    final changes = await showBulkEditSheet(context, _checked.length);
    if (changes == null || !mounted) return;
    await _applyBulk(changes, confirm: true);
  }

  /// Aplica o lote aos marcados; [confirm] pergunta antes (na volta do
  /// "Tirar os N e aplicar", já foi perguntado).
  Future<void> _applyBulk(
    SpecimenChanges changes, {
    required bool confirm,
  }) async {
    final ids = [..._checked]..sort();
    final count = ids.length;
    final repository = ref.read(specimenRepositoryProvider);
    // A seleção pode ter páginas não carregadas: o repositório conta (#366).
    final int blocked;
    final int locked;
    try {
      blocked = await repository.countAlphaBlocked(ids: ids, changes: changes);
      locked = await repository.countShinyBlocked(ids: ids, changes: changes);
    } on AppFailure catch (failure) {
      if (mounted) _showMessage(context.failureText(failure));
      return;
    }
    if (!mounted) return;
    final onlyAlpha = changes.count == 1 && blocked > 0;
    final onlyShiny = changes.count == 1 && locked > 0;
    if (confirm) {
      final labels = BulkLabels(
        context,
        ref.read(specimenOptionsProvider).value ?? const SpecimenOptions(),
        ref.read(trainersProvider).value ?? const <Trainer>[],
      );
      final confirmed = await confirmBulkEdit(
        context,
        count: count,
        summary: labels.summary(changes),
        alphaBlocked: blocked,
        onlyAlpha: onlyAlpha,
        shinyBlocked: locked,
        onlyShiny: onlyShiny,
      );
      if (!confirmed || !mounted) return;
    }
    try {
      final total = await repository.bulkUpdate(ids: ids, changes: changes);
      ref.read(slotActionsProvider).specimensChanged();
      if (!mounted) return;
      _setChecked({});
      // Só com o alfa (ou só com o shiny) no lote, os bloqueados não mudam.
      final updated = onlyAlpha
          ? total - blocked
          : onlyShiny
          ? total - locked
          : total;
      final l10n = context.l10n;
      _showMessage(switch ((blocked, locked)) {
        (0, 0) => l10n.specimensUpdated(updated),
        (_, 0) => l10n.specimensUpdatedAlphaBlocked(updated, blocked),
        (0, _) => l10n.specimensUpdatedShinyBlocked(updated, locked),
        _ => l10n.specimensUpdatedAlphaShinyBlocked(updated, blocked, locked),
      });
    } on GenderConflictFailure catch (failure) {
      if (mounted) await _showGenderConflicts(failure);
    } on BallConflictFailure catch (failure) {
      if (mounted && await _showBallConflicts(failure, ids) && mounted) {
        await _applyBulk(changes, confirm: false);
      }
    } on AppFailure catch (failure) {
      if (mounted) _showMessage(context.failureText(failure));
    }
  }

  /// Envia os marcados para um save, ou os traz de volta ao HOME; deu
  /// certo, sai do modo de seleção.
  Future<void> _bulkMove({required bool toHome}) async {
    final ids = [..._checked]..sort();
    final moved = toHome
        ? await bringBackMany(context, ref, ids)
        : await sendToGame(context, ref, ids);
    if (moved && mounted) _setChecked({});
  }

  /// Confirma (dizendo quantos estão depositados) e liberta os marcados.
  Future<void> _bulkRelease() async {
    final ids = [..._checked]..sort();
    final repository = ref.read(specimenRepositoryProvider);
    try {
      // Os marcados podem estar em páginas não carregadas: a API conta.
      final deposited = (await repository.fetchSpecimenIds(
        SpecimenQuery(ids: ids, status: SpecimenStatus.deposited),
      )).length;
      if (!mounted) return;
      final count = ids.length;
      final one = count == 1;
      final confirmed = await showConfirmDialog(
        context,
        icon: Icons.warning_amber_rounded,
        title: context.l10n.releaseSpecimensQuestion(count),
        message: [
          if (one)
            context.l10n.releaseRecordOne
          else
            context.l10n.releaseRecordMany,
          if (deposited > 0) context.l10n.releaseDeposited(deposited),
          context.l10n.cannotUndo,
        ].join(' '),
        confirmLabel: context.l10n.releaseAction,
        destructive: true,
      );
      if (!confirmed || !mounted) return;
      final released = await repository.bulkRelease(ids);
      ref.read(slotActionsProvider).specimensChanged();
      if (!mounted) return;
      _setChecked({});
      // O detalhe aberto ao lado pode ser de um libertado.
      if (ids.contains(_selectedId)) setState(() => _selectedId = null);
      _showMessage(context.l10n.specimensReleased(released));
    } on AppFailure catch (failure) {
      if (mounted) _showMessage(context.failureText(failure));
    }
  }

  /// Nada foi gravado; mostra quem impediu e oferece desmarcá-los.
  Future<void> _showGenderConflicts(GenderConflictFailure failure) async {
    final uncheck = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.impossibleGenderTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                '${context.failureText(failure)} ${context.l10n.nothingChangedSentence}',
              ),
              const SizedBox(height: 4),
              for (final c in failure.conflicts)
                Text('• ${prettifyName(c.formName)} (#${c.id})'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.close),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.uncheckThese),
          ),
        ],
      ),
    );
    if (uncheck ?? false) {
      _setChecked({..._checked}..removeAll(failure.conflicts.map((c) => c.id)));
    }
  }

  /// Nada foi gravado (#439): mostra quem tem a Pokébola impossível e
  /// oferece tirá-los e aplicar aos outros. `true` = tirou e é para
  /// aplicar de novo.
  Future<bool> _showBallConflicts(
    BallConflictFailure failure,
    List<int> ids,
  ) async {
    final conflicts = {for (final c in failure.conflicts) c.id};
    final rest = ids.where((id) => !conflicts.contains(id)).length;
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: Text(context.l10n.impossibleBallTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                '${context.failureText(failure)} ${context.l10n.nothingChangedSentence}',
              ),
              const SizedBox(height: 4),
              for (final c in failure.conflicts)
                Text('• ${prettifyName(c.formName)} (#${c.id})'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.ok),
          ),
          // Sem ninguém de fora do conflito, não há a quem aplicar.
          if (rest > 0)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.l10n.uncheckAndApply(conflicts.length)),
            ),
        ],
      ),
    );
    if (!(apply ?? false)) return false;
    _setChecked({..._checked}..removeAll(conflicts));
    return true;
  }

  /// Cadastro avulso: escolhe a forma e abre o formulário, sem depositar.
  Future<void> _create() async {
    final form = await showFormPicker(context);
    if (form == null || !mounted) return;
    final created = await Navigator.of(context, rootNavigator: true)
        .push<Specimen>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) =>
                SpecimenFormPage(form: form, depositAfterSave: false),
          ),
        );
    if (created == null || !mounted) return;
    ref.read(slotActionsProvider).specimensChanged();
    setState(() => _selectedId = created.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.specimenCreated)));
  }
}

/// Rótulo e explicação de cada situação, no menu "Situação".
/// O ícone de cada situação (#219), os mesmos do detalhe ("Disponível" e
/// "Depositado"); "Todos" não tem.
Widget? _statusIcon(SpecimenStatus status) => switch (status) {
  SpecimenStatus.all => null,
  SpecimenStatus.available => const Icon(Icons.radio_button_unchecked),
  SpecimenStatus.deposited => const SuccessIcon(Icons.inventory_2),
};

/// O nome e a explicação de cada situação, no menu Situação.
(String, String) _statusLabel(
  AppLocalizations l10n,
  SpecimenStatus status,
) => switch (status) {
  SpecimenStatus.all => (l10n.allLabel, l10n.statusAllHint),
  SpecimenStatus.available => (l10n.statusAvailable, l10n.statusAvailableHint),
  SpecimenStatus.deposited => (l10n.statusDeposited, l10n.statusDepositedHint),
};

/// Barra de filtros pensada para o celular: busca + botão Filtros numa
/// linha; filtros rápidos numa linha que não rola de lado (Situação num
/// menu; shiny, alfa e GO só com o ícone); e, só quando há filtros
/// avançados ativos, uma linha com os chips removíveis deles.
class _Filters extends StatelessWidget {
  const _Filters({
    required this.query,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onSearchCleared,
    required this.onChanged,
    required this.selectedCount,
    required this.onlySelected,
    required this.onOnlySelectedChanged,
  });

  final SpecimenQuery query;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onSearchCleared;
  final ValueChanged<SpecimenQuery> onChanged;

  /// Marcados para o lote (0 = fora do modo de seleção).
  final int selectedCount;
  final bool onlySelected;
  final ValueChanged<bool> onOnlySelectedChanged;

  @override
  Widget build(BuildContext context) {
    final count = query.advancedCount;
    final quick = <Widget>[
      // No modo de seleção, o primeiro chip lista só os marcados.
      if (selectedCount > 0)
        FilterChip(
          avatar: const Icon(Icons.checklist),
          label: Text(context.l10n.onlySelected(selectedCount)),
          selected: onlySelected,
          onSelected: onOnlySelectedChanged,
        ),
      MenuChip(
        label: context.l10n.filterSituation,
        icons: [?_statusIcon(query.status)],
        tooltip: query.status == SpecimenStatus.all
            ? null
            : context.l10n.filterSituationValue(
                _statusLabel(context.l10n, query.status).$1,
              ),
        selected: query.status != SpecimenStatus.all,
        menuChildren: [
          MenuHeader(context.l10n.dexSituation),
          for (final status in SpecimenStatus.values)
            if (_statusLabel(context.l10n, status) case (
              final label,
              final hint,
            ))
              RadioMenuButton<SpecimenStatus>(
                value: status,
                groupValue: query.status,
                onChanged: (s) => onChanged(query.copyWith(status: s!)),
                child: MenuOptionText(
                  label,
                  hint,
                  leading: switch (_statusIcon(status)) {
                    final Icon icon => Icon(
                      icon.icon,
                      color: icon.color,
                      size: 18,
                    ),
                    _ => null,
                  },
                ),
              ),
        ],
      ),
      // Situação · Jogo · Raridade (#251), a mesma ordem das Caçadas.
      _GameChip(query: query, onChanged: onChanged),
      // Raridade (#217): shiny e alfa num chip com menu, como Situação e
      // Jogo, em vez de dois chips só de ícone.
      MenuChip(
        label: context.l10n.rarity,
        icons: [
          if (query.shinyOnly) const ShinyIcon(size: 18, semanticLabel: null),
          if (query.alphaOnly) const AlphaIcon(size: 18, semanticLabel: null),
        ],
        tooltip: query.shinyOnly || query.alphaOnly
            ? context.l10n.rarityValue(
                joinLabels(context.l10n, [
                  if (query.shinyOnly) context.l10n.rarityShinyLower,
                  if (query.alphaOnly) context.l10n.rarityAlphaLower,
                ]),
              )
            : null,
        selected: query.shinyOnly || query.alphaOnly,
        menuChildren: [
          MenuHeader(context.l10n.rarity),
          CheckboxMenuButton(
            value: !query.shinyOnly && !query.alphaOnly,
            closeOnActivate: false,
            // Já sem filtro, não há o que limpar.
            onChanged: query.shinyOnly || query.alphaOnly
                ? (_) => onChanged(
                    query.copyWith(shinyOnly: false, alphaOnly: false),
                  )
                : null,
            child: MenuOptionText(
              context.l10n.rarityAny,
              context.l10n.rarityAnyHint,
            ),
          ),
          CheckboxMenuButton(
            value: query.shinyOnly,
            closeOnActivate: false,
            onChanged: (on) => onChanged(query.copyWith(shinyOnly: on!)),
            child: MenuOptionText(
              context.l10n.markShiny,
              context.l10n.rarityShinyHint,
              leading: const ShinyIcon(size: 18, semanticLabel: null),
            ),
          ),
          CheckboxMenuButton(
            value: query.alphaOnly,
            closeOnActivate: false,
            onChanged: (on) => onChanged(query.copyWith(alphaOnly: on!)),
            child: MenuOptionText(
              context.l10n.markAlpha,
              context.l10n.rarityAlphaHint,
              leading: const AlphaIcon(size: 18, semanticLabel: null),
            ),
          ),
          // As caixas não fecham o menu a cada toque; fechar é o próprio
          // `closeOnActivate` deste botão.
          Align(
            alignment: Alignment.centerRight,
            child: MenuItemButton(
              onPressed: () {},
              child: Text(context.l10n.doneAction),
            ),
          ),
        ],
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: SearchField(
                  controller: searchController,
                  hintText: context.l10n.specimenSearchHint,
                  onChanged: onSearchChanged,
                  onSubmitted: onSearchSubmitted,
                  onCleared: onSearchCleared,
                ),
              ),
              IconButton(
                tooltip: context.l10n.filtersTitle,
                onPressed: () async {
                  final applied = await showSpecimenFilters(context, query);
                  if (applied != null) onChanged(applied);
                },
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: const Icon(Icons.tune),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          // Nunca rola de lado: grupos de opções ficam num chip com menu e,
          // se ainda faltar largura, os chips quebram linha.
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: quick,
          ),
        ),
        ActiveFilterChips(query: query, onChanged: onChanged),
      ],
    );
  }
}

/// Título do modo de seleção: "N selecionados" e, se houver marcados fora
/// dos resultados da [query], "M fora da lista" (o lote vale para todos).
class _SelectionTitle extends ConsumerWidget {
  const _SelectionTitle({required this.checked, required this.query});

  final Set<int> checked;

  /// `null` quando todos os marcados estão na lista ("Só selecionados").
  final SpecimenQuery? query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = this.query;
    final inList = query == null
        ? null
        : ref.watch(specimenIdsProvider(query)).value?.toSet();
    final outside = inList == null
        ? 0
        : checked.where((id) => !inList.contains(id)).length;
    final n = checked.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.l10n.selectedCount(n)),
        if (outside > 0)
          Text(
            context.l10n.outsideList(outside),
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// Lista paginada: o total vem da 1ª página e cada item observa só a página
/// em que está, carregada quando aparece na tela.
class SpecimenList extends ConsumerWidget {
  const SpecimenList({
    required this.query,
    required this.onTap,
    this.selectedId,
    this.checkedIds,
    this.onLongPress,
    super.key,
  });

  final SpecimenQuery query;
  final int? selectedId;
  final ValueChanged<Specimen> onTap;

  /// Marcados no modo de seleção; `null` = fora dele.
  final Set<int>? checkedIds;
  final ValueChanged<Specimen>? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firstPage = specimenPageProvider((query: query, page: 1));
    return switch (ref.watch(firstPage)) {
      AsyncData(value: final page) when page.count == 0 => EmptyView(
        message: context.l10n.noSpecimensFound,
      ),
      AsyncData(value: final page) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResultCount(query: query, count: page.count),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: () {
                ref.invalidate(specimenPageProvider);
                return ref.read(firstPage.future);
              },
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 88), // espaço do +
                itemCount: page.count,
                itemBuilder: (context, i) => _SpecimenItem(
                  query: query,
                  index: i,
                  selectedId: selectedId,
                  checkedIds: checkedIds,
                  onTap: onTap,
                  onLongPress: onLongPress,
                ),
              ),
            ),
          ),
        ],
      ),
      AsyncError(:final error) => ErrorView(
        error: error,
        onRetry: () => ref.invalidate(firstPage),
      ),
      _ => const LoadingView(),
    };
  }
}

/// O chip Jogo do inventário (#201): a folha Jogo com "Capturados em" (os
/// jogos dos seus OTs) e "Podem ir para" (os jogos dos seus saves que
/// recebem do HOME). Sem nenhum dos dois, o chip não aparece.
class _GameChip extends ConsumerWidget {
  const _GameChip({required this.query, required this.onChanged});

  final SpecimenQuery query;
  final ValueChanged<SpecimenQuery> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(versionOrderProvider);
    List<String> sorted(Iterable<String?> versions) => [
      ...{...versions.nonNulls},
    ]..sort(order);
    final trainers = ref.watch(trainersProvider).value ?? const <Trainer>[];
    final saves = ref.watch(savesProvider).value ?? const <Save>[];
    final otGames = sorted(trainers.map((t) => t.version));
    final fitGames = sorted([
      for (final s in saves)
        if (!s.isOneWay) s.trainer.version,
    ]);
    if (otGames.isEmpty && fitGames.isEmpty) return const SizedBox.shrink();
    final games = [...query.otVersions, ...query.fitVersions];
    int? countOf(SpecimenQuery q) =>
        ref.watch(specimenPageProvider((query: q, page: 1))).value?.count;
    Widget count(SpecimenQuery q) => Text(
      '${countOf(q) ?? ''}',
      style: Theme.of(context).textTheme.bodySmall,
    );
    final names = joinLabels(context.l10n, [
      ...{for (final g in games) versionLabel(g)},
    ]);
    return FilterChip(
      tooltip: games.isEmpty ? null : context.l10n.filterGameValue(names),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (games.isEmpty)
            Text(context.l10n.fieldGame)
          else
            ChipIcons([
              for (final g in {...games}) GameIcon(g, size: 18),
            ], semanticLabel: context.l10n.filterGameValue(names)),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
      selected: games.isNotEmpty,
      // Um jogo só marcado: o chip na cor dele (#203).
      selectedColor: {...games}.length == 1
          ? versionTone(games.first, Theme.of(context).brightness)?.background
          : null,
      showCheckmark: false,
      onSelected: (_) async {
        final picked = await showGamePicker(
          context,
          sections: [
            GamePickerSection(
              title: context.l10n.caughtIn,
              hint: context.l10n.caughtInHint,
              versions: otGames,
              selected: query.otVersions,
              count: (v) => count(query.copyWith(otVersions: [v])),
            ),
            GamePickerSection(
              title: context.l10n.canGoTo,
              hint: context.l10n.canGoToHint,
              versions: fitGames,
              selected: query.fitVersions,
              count: (v) => count(query.copyWith(fitVersions: [v])),
            ),
          ],
          applyLabel: (ref, draft) {
            final n = ref
                .watch(
                  specimenPageProvider((
                    query: query.copyWith(
                      otVersions: draft[0],
                      fitVersions: draft[1],
                    ),
                    page: 1,
                  )),
                )
                .value
                ?.count;
            return n == null
                ? context.l10n.showResults
                : context.l10n.showSpecimens(n);
          },
        );
        if (picked != null) {
          onChanged(
            query.copyWith(otVersions: picked[0], fitVersions: picked[1]),
          );
        }
      },
    );
  }
}

/// O filtro do chip Jogo em palavras (#201): "capturados em Sword ou
/// Scarlet e podem ir para Legends: Z-A"; `null` sem ele.
String? gameFilterLabel(AppLocalizations l10n, SpecimenQuery query) {
  String or(List<String> versions) =>
      joinAlternatives(l10n, [for (final v in versions) versionLabel(v)]);

  final parts = [
    if (query.otVersions.isNotEmpty)
      l10n.gameFilterCaughtIn(or(query.otVersions)),
    if (query.fitVersions.isNotEmpty)
      l10n.gameFilterCanGoTo(or(query.fitVersions)),
  ];
  return parts.isEmpty ? null : joinLabels(l10n, parts);
}

/// Contador acima da lista: "1.159 espécimes" sem filtro, ou
/// "42 de 1.159 espécimes" com filtro. O [count] é o total da consulta (vem
/// da 1ª página); o total geral vem da mesma consulta sem filtros, que fica
/// em cache (sem filtro, é a mesma requisição).
class ResultCount extends ConsumerWidget {
  const ResultCount({required this.query, required this.count, super.key});

  final SpecimenQuery query;
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Com filtro, o total geral aparece assim que carregar; até lá, só o
    // número filtrado.
    final total = query.hasFilters
        ? ref
              .watch(specimenPageProvider((query: emptySpecimenQuery, page: 1)))
              .value
              ?.count
        : null;
    final games = gameFilterLabel(context.l10n, query);
    final text = [
      if (total == null)
        context.l10n.resultCount(count)
      else
        context.l10n.resultCountOf(count, total),
      ?games,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

class _SpecimenItem extends ConsumerWidget {
  const _SpecimenItem({
    required this.query,
    required this.index,
    required this.selectedId,
    required this.checkedIds,
    required this.onTap,
    required this.onLongPress,
  });

  final SpecimenQuery query;
  final int index;
  final int? selectedId;
  final Set<int>? checkedIds;
  final ValueChanged<Specimen> onTap;
  final ValueChanged<Specimen>? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (query: query, page: index ~/ specimenPageSize + 1);
    final offset = index % specimenPageSize;
    return switch (ref.watch(specimenPageProvider(key))) {
      AsyncData(value: final page) when offset < page.results.length =>
        SpecimenListTile(
          specimen: page.results[offset],
          selected: page.results[offset].id == selectedId,
          checked: checkedIds?.contains(page.results[offset].id),
          onTap: () => onTap(page.results[offset]),
          onLongPress: onLongPress == null
              ? null
              : () => onLongPress!(page.results[offset]),
        ),
      // A lista encolheu entre páginas (ex.: libertado): nada a mostrar.
      AsyncData() => const SizedBox.shrink(),
      // O erro aparece uma vez, no primeiro item da página.
      AsyncError() when offset == 0 => ListTile(
        leading: const Icon(Icons.error_outline),
        title: Text(context.l10n.loadMoreSpecimensError),
        trailing: TextButton(
          onPressed: () => ref.invalidate(specimenPageProvider(key)),
          child: Text(context.l10n.tryAgain),
        ),
      ),
      AsyncError() => const SizedBox.shrink(),
      _ => const ListTile(
        leading: SizedBox.square(dimension: 48),
        title: LinearProgressIndicator(),
      ),
    };
  }
}

class SpecimenListTile extends StatelessWidget {
  const SpecimenListTile({
    required this.specimen,
    required this.onTap,
    this.selected = false,
    this.checked,
    this.onLongPress,
    super.key,
  });

  final Specimen specimen;
  final bool selected;
  final VoidCallback onTap;

  /// No modo de seleção, se está marcado (mostra a caixa); `null` = fora do
  /// modo.
  final bool? checked;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final form = specimen.formRef;
    return ListTile(
      key: ValueKey('specimen-${specimen.id}'),
      selected: selected || (checked ?? false),
      leading: PokemonSprite(url: specimen.spriteUrl, size: 48),
      title: SpecimenHeadline(
        name: specimen.displayName,
        pokeballSpriteUrl: specimen.pokeballSpriteUrl,
        pokeballLabel: specimen.pokeball == null
            ? null
            : prettifyName(specimen.pokeball!),
        gender: specimen.gender,
        isShiny: specimen.isShiny,
        isAlpha: specimen.isAlpha,
        isFromGo: specimen.isFromGo,
      ),
      // Espécie e nº da dex nacional (a pokébola subiu para o título).
      subtitle: form == null
          ? null
          : Text('${form.displayName} · ${form.dexNumber}'),
      trailing: switch (checked) {
        final bool value => Checkbox(value: value, onChanged: (_) => onTap()),
        null when specimen.isDeposited => Tooltip(
          message: context.l10n.depositedLabel,
          child: const Icon(Icons.inventory_2_outlined),
        ),
        null => null,
      },
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
