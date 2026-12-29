import 'package:shared_preferences/shared_preferences.dart';

/// Guarda a última caçada usada neste aparelho (#494): a do +1 dos Atalhos
/// e da ação rápida "Continuar caçada". É deste aparelho, como o intervalo
/// no +1: não vai para o arquivo de dados nem para o sync.
abstract interface class LastHuntStorage {
  Future<int?> read();
  Future<void> write(int huntId);
}

/// No `shared_preferences`.
class PrefsLastHuntStorage implements LastHuntStorage {
  const PrefsLastHuntStorage();

  static const key = 'last_hunt';

  @override
  Future<int?> read() async =>
      (await SharedPreferences.getInstance()).getInt(key);

  @override
  Future<void> write(int huntId) async {
    await (await SharedPreferences.getInstance()).setInt(key, huntId);
  }
}

class InMemoryLastHuntStorage implements LastHuntStorage {
  InMemoryLastHuntStorage([this._id]);

  int? _id;

  @override
  Future<int?> read() async => _id;

  @override
  Future<void> write(int huntId) async => _id = huntId;
}
