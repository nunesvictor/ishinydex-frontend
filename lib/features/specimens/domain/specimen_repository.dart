import 'package:ishinydex/core/network/paginated.dart';
import 'package:ishinydex/features/personal_dex/domain/models.dart';
import 'package:ishinydex/features/specimens/domain/models.dart';

abstract interface class SpecimenRepository {
  /// Specimens da forma [formId] que ainda não estão depositados.
  Future<List<Specimen>> fetchAvailable(int formId);

  Future<Specimen> fetchSpecimen(int specimenId);

  /// Página [page] do inventário, filtrada por [query].
  Future<Paginated<Specimen>> fetchSpecimens(
    SpecimenQuery query, {
    required int page,
    required int pageSize,
  });

  /// Ids de todos os specimens do filtro, na ordem da lista (para
  /// "selecionar todos os resultados").
  Future<List<int>> fetchSpecimenIds(SpecimenQuery query);

  /// Aplica [changes] a todos os [ids], tudo ou nada. Devolve quantos foram
  /// atualizados. Gênero impossível para algum → [GenderConflictFailure].
  Future<int> bulkUpdate({
    required List<int> ids,
    required SpecimenChanges changes,
  });

  /// Quantos dos [ids] o lote [changes] não consegue marcar como alfa
  /// (marca de origem ou forma, já com o OT do lote; #366). 0 quando o
  /// lote não marca alfa.
  Future<int> countAlphaBlocked({
    required List<int> ids,
    required SpecimenChanges changes,
  });

  /// Quantos dos [ids] o lote [changes] não consegue marcar como shiny: os
  /// de forma shiny locked que não eram shiny (#457). 0 quando o lote não
  /// marca shiny.
  Future<int> countShinyBlocked({
    required List<int> ids,
    required SpecimenChanges changes,
  });

  /// Formas cujo nome contém [search] (primeiros resultados).
  Future<List<FormRef>> searchForms(String search);

  Future<Specimen> create(SpecimenDraft draft);

  /// Edita o specimen; a forma não muda.
  Future<Specimen> update(int specimenId, SpecimenDraft draft);

  /// Começa ([visiting]) ou encerra a visita ao Pokémon Champions (#174).
  Future<Specimen> setChampionsVisit(int specimenId, {required bool visiting});

  /// Liberta (apaga) o specimen. Se estava depositado, o slot fica faltante.
  Future<void> release(int specimenId);

  /// Liberta todos os [ids], tudo ou nada; os depositados deixam o slot
  /// faltante. Devolve quantos foram libertados.
  Future<int> bulkRelease(List<int> ids);

  Future<FormDetail> fetchForm(int formId);

  Future<SpecimenOptions> fetchOptions();

  Future<List<Trainer>> fetchTrainers();

  /// Cria um treinador original; [version] é o `name` de uma [GameVersion].
  Future<Trainer> createTrainer({
    required String name,
    required String trainerId,
    String? version,
  });

  /// Versões de jogo em ordem de lançamento.
  Future<List<GameVersion>> fetchVersions();

  /// Saves do usuário.
  Future<List<Save>> fetchSaves();

  /// Torna o treinador [trainerId] um save. Só treinadores de jogos ligados
  /// ao HOME ([Save.homeVersions]): os que recebem e os só de ida.
  Future<Save> createSave({required int trainerId, String label = ''});

  /// Muda o apelido e/ou o Shiny Charm do save; o Charm só em jogo que o
  /// tem ([Save.canHaveShinyCharm]), senão falha (`ValidationFailure`).
  /// Edita o save; o [language] fica como está com [Keep], e `SetTo(null)`
  /// o apaga (#411).
  Future<Save> updateSave(
    int saveId, {
    String? label,
    bool? hasShinyCharm,
    FieldEdit<String> language = const Keep(),
  });

  /// Marca (ou desmarca, [used] falso) o encontro único da forma [formId]
  /// como gasto no save (#458): ele sai das caçadas dela.
  Future<Save> setEncounterUsed(int saveId, int formId, {required bool used});

  /// Apaga o save; com espécimes nele, falha (`ValidationFailure`).
  Future<void> deleteSave(int saveId);

  /// Leva os [ids] para o save [saveId] (`null` = de volta ao HOME), tudo
  /// ou nada. Devolve quantos mudaram de lugar.
  Future<int> transfer(List<int> ids, {required int? saveId});

  /// O espécime evoluiu ou trocou de forma fora do HOME (#456): passa a
  /// ser a forma [formId] e sai do slot da forma antiga.
  Future<Specimen> evolve(int specimenId, {required int formId});

  /// As formas com que o espécime pode voltar ao HOME (#456): as evoluções
  /// e as outras formas do grupo dele. Vazio: só volta igual.
  Future<List<FormRef>> fetchReturnForms(int specimenId);
}
