import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:ishinydex/core/network/paginated.dart';
import 'package:ishinydex/fake/fake_backend.dart';
import 'package:ishinydex/features/personal_dex/data/last_dex_storage.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/personal_dex/domain/personal_dex_repository.dart';
import 'package:ishinydex/features/specimens/specimen_providers.dart';
import 'package:ishinydex/features/teams/teams_providers.dart';

/// O backend local: os dados do aparelho (modo local) ou de exemplo
/// (demonstração).
final personalDexRepositoryProvider = Provider<PersonalDexRepository>(
  (ref) => ref.watch(fakeBackendProvider),
);

/// O catálogo diz em que jogos cada espécie está: sem isso (a demonstração
/// fixa, um catálogo antigo), as caçadas ficam sem o filtro "Jogo".
final knowsGamesProvider = Provider<bool>(
  (ref) => ref.watch(fakeBackendProvider).catalog?.hasPokedexes ?? false,
);

/// O catálogo diz quais formas podem ser alfa: o motivo "Sem shiny alfa" (#280).
final knowsAlphasProvider = Provider<bool>(
  (ref) => ref.watch(fakeBackendProvider).catalog?.hasAlphaForms ?? false,
);

final lastDexStorageProvider = Provider<LastDexStorage>(
  (ref) => PrefsLastDexStorage(),
);

final FutureProvider<List<PersonalDex>> dexListProvider =
    FutureProvider.autoDispose<List<PersonalDex>>(
      (ref) => ref.watch(personalDexRepositoryProvider).fetchDexes(),
    );

final FutureProviderFamily<PersonalDex, int> dexProvider = FutureProvider
    .autoDispose
    .family<PersonalDex, int>(
      (ref, dexId) => ref.watch(personalDexRepositoryProvider).fetchDex(dexId),
    );

final FutureProviderFamily<List<BoxSummary>, int> boxesProvider = FutureProvider
    .autoDispose
    .family<List<BoxSummary>, int>(
      (ref, dexId) =>
          ref.watch(personalDexRepositoryProvider).fetchBoxes(dexId),
    );

final FutureProviderFamily<List<GenerationProgress>, int> generationsProvider =
    FutureProvider.autoDispose.family<List<GenerationProgress>, int>(
      (ref, dexId) =>
          ref.watch(personalDexRepositoryProvider).fetchGenerations(dexId),
    );

/// As últimas adições do dex (#447).
final FutureProviderFamily<RecentAdditions, int> recentAdditionsProvider =
    FutureProvider.autoDispose.family<RecentAdditions, int>(
      (ref, dexId) =>
          ref.watch(personalDexRepositoryProvider).fetchRecentAdditions(dexId),
    );

/// O que se escolhe no "Novo PersonalDex" e muda a simulação.
typedef NewDexOptions = ({DexRecipe recipe, bool forceNewBox});

/// Simulação de um dex novo com as chaves e a opção de "nova box a cada
/// geração".
final FutureProviderFamily<DexPreview, NewDexOptions> dexPreviewProvider =
    FutureProvider.autoDispose.family<DexPreview, NewDexOptions>(
      (ref, options) => ref
          .watch(personalDexRepositoryProvider)
          .previewNewDex(
            recipe: options.recipe,
            forceNewBox: options.forceNewBox,
          ),
    );

typedef BoxKey = ({int dexId, int boxId});

final FutureProviderFamily<List<Slot>, BoxKey> slotsProvider = FutureProvider
    .autoDispose
    .family<List<Slot>, BoxKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .fetchSlots(dexId: key.dexId, boxId: key.boxId),
    );

typedef SlotSearchKey = ({int dexId, String search});

/// Resultados da busca no dex (nome ou número da forma).
final FutureProviderFamily<List<Slot>, SlotSearchKey> slotSearchProvider =
    FutureProvider.autoDispose.family<List<Slot>, SlotSearchKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .searchSlots(dexId: key.dexId, search: key.search),
    );

const huntPageSize = 20;

typedef HuntPageKey = ({int dexId, HuntQuery query, int page});

/// Uma página da lista de caçadas. Como no inventário, cada item observa só
/// a página em que está (rolagem infinita sem estado extra).
final FutureProviderFamily<Paginated<Hunt>, HuntPageKey> huntPageProvider =
    FutureProvider.autoDispose.family<Paginated<Hunt>, HuntPageKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .fetchHunts(
            key.dexId,
            key.query,
            page: key.page,
            pageSize: huntPageSize,
          ),
    );

typedef HuntBoxesKey = ({int dexId, HuntQuery query});

/// As boxes da lista de caçadas (#282): os cabeçalhos com o mapa e a
/// contagem de cada uma.
final FutureProviderFamily<List<HuntBox>, HuntBoxesKey> huntBoxesProvider =
    FutureProvider.autoDispose.family<List<HuntBox>, HuntBoxesKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .fetchHuntBoxes(key.dexId, key.query),
    );

typedef PendingKey = ({int dexId, HuntQuery query});

/// Os caçados sem depósito do dex (#475), com os motivos da Faltam (#488):
/// o aviso, a folha e o botão do item.

final FutureProviderFamily<List<PendingDeposit>, PendingKey>
pendingDepositsProvider = FutureProvider.autoDispose
    .family<List<PendingDeposit>, PendingKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .fetchPendingDeposits(key.dexId, key.query),
    );

/// Onde depositar o shiny recém-registrado (#475), no "Encontrei!".
final FutureProviderFamily<List<PendingDeposit>, int> depositTargetsProvider =
    FutureProvider.autoDispose.family<List<PendingDeposit>, int>(
      (ref, specimenId) => ref
          .watch(personalDexRepositoryProvider)
          .fetchDepositTargets(specimenId),
    );

typedef FormSlotsKey = ({int dexId, String formIds});

/// Slots de um dex com estas formas (`formIds` da chave: ids por
/// vírgula, para a chave do provider comparar por valor). A aba Espécie do
/// painel usa para saber quais formas da linha evolutiva estão no dex.
final FutureProviderFamily<List<Slot>, FormSlotsKey> formSlotsProvider =
    FutureProvider.autoDispose.family<List<Slot>, FormSlotsKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .fetchSlotsByForms(
            dexId: key.dexId,
            formIds: [for (final id in key.formIds.split(',')) int.parse(id)],
          ),
    );

typedef LinkPreviewKey = ({int dexId, bool strict});

/// Prévia de "Depositar automaticamente" (nada é salvo).
final FutureProviderFamily<LinkResult, LinkPreviewKey> linkPreviewProvider =
    FutureProvider.autoDispose.family<LinkResult, LinkPreviewKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .linkSpecimens(key.dexId, strict: key.strict, dryRun: true),
    );

final slotActionsProvider = Provider<SlotActions>(SlotActions.new);

final dexActionsProvider = Provider<DexActions>(DexActions.new);

/// Renomear e apagar um PersonalDex, invalidando o que mostra o dex.
class DexActions {
  DexActions(this._ref);

  final Ref _ref;

  Future<PersonalDex> update(
    int dexId, {
    required String name,
    required bool isShinyDex,
  }) async {
    final dex = await _ref
        .read(personalDexRepositoryProvider)
        .updateDex(dexId, name: name, isShinyDex: isShinyDex);
    _ref
      ..invalidate(dexProvider(dexId))
      ..invalidate(dexListProvider)
      // Shiny dex muda o sprite dos slots.
      ..invalidate(slotsProvider);
    return dex;
  }

  /// Apaga o dex. Os espécimes que estavam nele ficam disponíveis, então o
  /// inventário também recarrega.
  Future<void> delete(int dexId) async {
    await _ref.read(personalDexRepositoryProvider).deleteDex(dexId);
    _ref.read(slotActionsProvider).specimensChanged();
  }

  /// Traz o dex para o padrão de hoje (#308). Slots e boxes mudam, e os
  /// espécimes das formas que saíram voltam ao inventário.
  Future<PersonalDex> applyUpdate(
    int dexId, {
    required DexUpdateMode mode,
    required bool dropRemoved,
  }) async {
    final dex = await _ref
        .read(personalDexRepositoryProvider)
        .applyDexUpdate(dexId, mode: mode, dropRemoved: dropRemoved);
    _ref
      ..invalidate(dexUpdateProvider)
      ..read(slotActionsProvider).specimensChanged();
    return dex;
  }

  /// "Agora não" ou "Não atualizar" (#308) para a mudança [signature].
  Future<PersonalDex> snoozeUpdate(
    int dexId, {
    required String signature,
    required bool ignore,
  }) async {
    final dex = await _ref
        .read(personalDexRepositoryProvider)
        .snoozeDexUpdate(dexId, signature: signature, ignore: ignore);
    _ref
      ..invalidate(dexProvider(dexId))
      ..invalidate(dexListProvider);
    return dex;
  }
}

typedef DexUpdateKey = ({int dexId, bool dropRemoved});

/// O que mudou no padrão desde que o dex foi criado (#308), com as formas
/// que saíram fora do dex ou mantidas; `null` sem mudança.
final FutureProviderFamily<DexUpdatePreview?, DexUpdateKey> dexUpdateProvider =
    FutureProvider.autoDispose.family<DexUpdatePreview?, DexUpdateKey>(
      (ref, key) => ref
          .watch(personalDexRepositoryProvider)
          .previewDexUpdate(key.dexId, dropRemoved: key.dropRemoved),
    );

/// Depositar, libertar e editar specimens de um slot, invalidando o que a
/// tela mostra (slots, contagens da box, do dex e da lista).
class SlotActions {
  SlotActions(this._ref);

  final Ref _ref;

  PersonalDexRepository get _repository =>
      _ref.read(personalDexRepositoryProvider);

  Future<Slot> deposit(Slot slot, {required int specimenId}) async {
    final updated = await _repository.deposit(
      slotId: slot.id,
      specimenId: specimenId,
    );
    _refresh(slot);
    return updated;
  }

  /// Deposita os caçados sem depósito [pending] (#475), um a um.
  Future<void> depositPending(List<PendingDeposit> pending) async {
    for (final p in pending) {
      await deposit(p.slot, specimenId: p.specimenId);
    }
  }

  /// Desfaz o depósito de [updated], que antes estava como [before]: o
  /// normal que estava lá volta para a casa, ou ela fica vazia (#475).
  Future<void> undoDeposit(Slot before, Slot updated) async {
    if (before.specimen case final previous?) {
      await deposit(before, specimenId: previous.id);
    } else {
      await withdraw(updated);
    }
  }

  /// Retira o specimen do slot sem apagá-lo: ele volta ao inventário,
  /// disponível, e o slot fica faltante. Desfazer = [deposit] de novo.
  Future<void> withdraw(Slot slot) async {
    await _repository.withdraw(slot.id);
    _ref.invalidate(specimenProvider(slot.specimen!.id));
    _refresh(slot);
  }

  /// Depositar automaticamente no dex [dexId]; recarrega tudo que mostra
  /// slots e contagens.
  Future<LinkResult> linkSpecimens(int dexId, {required bool strict}) async {
    final result = await _repository.linkSpecimens(dexId, strict: strict);
    specimensChanged();
    _ref.invalidate(linkPreviewProvider);
    return result;
  }

  /// Liberta (apaga) o specimen do slot; o slot fica faltante.
  Future<void> release(Slot slot) async {
    await _ref.read(specimenRepositoryProvider).release(slot.specimen!.id);
    _refresh(slot);
  }

  /// O specimen do slot foi editado: apelido, bola e shiny/alfa aparecem na
  /// box e no painel de detalhe.
  void specimenEdited(Slot slot) {
    _ref.invalidate(specimenProvider(slot.specimen!.id));
    _refresh(slot);
  }

  /// Specimen criado, editado ou libertado fora da tela do dex (inventário):
  /// recarrega tudo que mostra slots e contagens.
  void specimensChanged() => _ref
    ..invalidate(specimenPageProvider)
    ..invalidate(specimenIdsProvider)
    ..invalidate(ownedFormsProvider)
    ..invalidate(specimenProvider)
    ..invalidate(awaySpecimensProvider)
    ..invalidate(dexListProvider)
    ..invalidate(dexProvider)
    ..invalidate(boxesProvider)
    ..invalidate(generationsProvider)
    ..invalidate(recentAdditionsProvider)
    ..invalidate(slotsProvider)
    ..invalidate(huntPageProvider)
    ..invalidate(huntBoxesProvider)
    ..invalidate(pendingDepositsProvider)
    ..invalidate(depositTargetsProvider);

  /// Liberta um specimen pelo id (inventário), esteja depositado ou não.
  Future<void> releaseSpecimen(int specimenId) async {
    await _ref.read(specimenRepositoryProvider).release(specimenId);
    specimensChanged();
  }

  void _refresh(Slot slot) {
    final dexId = slot.personalDex;
    // O inventário (outra aba, viva em segundo plano) mostra a situação.
    _ref
      ..invalidate(specimenPageProvider)
      ..invalidate(dexListProvider)
      // Os caçados sem depósito (#475) mudam com qualquer depósito.
      ..invalidate(pendingDepositsProvider)
      ..invalidate(depositTargetsProvider)
      ..invalidate(huntBoxesProvider);
    if (dexId == null) return;
    _ref
      // A lista de caçadas pode estar embaixo, na pilha de navegação.
      ..invalidate(huntPageProvider)
      ..invalidate(slotsProvider((dexId: dexId, boxId: slot.box.id)))
      ..invalidate(boxesProvider(dexId))
      ..invalidate(generationsProvider(dexId))
      ..invalidate(dexProvider(dexId));
  }
}
