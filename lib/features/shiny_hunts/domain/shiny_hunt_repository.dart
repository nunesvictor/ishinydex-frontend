import 'package:ishinydex/features/shiny_hunts/domain/hunt_log.dart';
import 'package:ishinydex/features/shiny_hunts/domain/models.dart';

/// As caçadas em andamento e pausadas (#164).
abstract interface class ShinyHuntRepository {
  Future<List<ShinyHunt>> fetchShinyHunts();

  /// Cria ([ShinyHunt.id] 0) ou grava a caçada. Só um cronômetro roda por
  /// vez: começar outro com um rodando é recusado. O quanto a contagem
  /// andou e o cronômetro entram no registro das sessões (#508) no horário
  /// [at] (sem ele, agora): o dos Atalhos é o do toque.
  Future<ShinyHunt> saveShinyHunt(ShinyHunt hunt, {DateTime? at});

  /// As ações anotadas da caçada (#508), sem ordem.
  List<HuntEvent> huntEvents(int huntId);

  /// Apaga a caçada (excluir uma pausada, ou o fim pelo "Encontrei!"), e o
  /// registro das sessões junto.
  Future<void> deleteShinyHunt(int huntId);
}
