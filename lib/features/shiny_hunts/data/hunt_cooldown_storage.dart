import 'package:shared_preferences/shared_preferences.dart';

/// Guarda o intervalo no +1 do modo foco (#473). Vale para todas as
/// caçadas e é deste aparelho: não vai para o arquivo de dados nem para o
/// sync, como o tema e o idioma.
abstract interface class HuntCooldownStorage {
  Future<bool> read();
  Future<void> write({required bool on});
}

/// No `shared_preferences` (na web, o `localStorage`).
class PrefsHuntCooldownStorage implements HuntCooldownStorage {
  const PrefsHuntCooldownStorage();

  static const key = 'hunt_cooldown';

  @override
  Future<bool> read() async =>
      (await SharedPreferences.getInstance()).getBool(key) ?? false;

  @override
  Future<void> write({required bool on}) async {
    await (await SharedPreferences.getInstance()).setBool(key, on);
  }
}

class InMemoryHuntCooldownStorage implements HuntCooldownStorage {
  InMemoryHuntCooldownStorage([this._on = false]);

  bool _on;

  @override
  Future<bool> read() async => _on;

  @override
  Future<void> write({required bool on}) async => _on = on;
}
