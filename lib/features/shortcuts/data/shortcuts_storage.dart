import 'package:ishinydex/features/shortcuts/domain/shortcuts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Guarda Ajustes → Atalhos e Siri (#494). É deste aparelho: não vai para
/// o arquivo de dados nem para o sync.
abstract interface class ShortcutsStorage {
  Future<ShortcutsSettings> read();
  Future<void> write(ShortcutsSettings settings);
}

/// No `shared_preferences`.
class PrefsShortcutsStorage implements ShortcutsStorage {
  const PrefsShortcutsStorage();

  static const fixedKey = 'shortcuts_fixed_hunt';
  static const vibrateKey = 'shortcuts_vibrate';

  @override
  Future<ShortcutsSettings> read() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      fixedHunt: prefs.getInt(fixedKey),
      vibrate: prefs.getBool(vibrateKey) ?? true,
    );
  }

  @override
  Future<void> write(ShortcutsSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    if (settings.fixedHunt case final id?) {
      await prefs.setInt(fixedKey, id);
    } else {
      await prefs.remove(fixedKey);
    }
    await prefs.setBool(vibrateKey, settings.vibrate);
  }
}

class InMemoryShortcutsStorage implements ShortcutsStorage {
  InMemoryShortcutsStorage([this._settings = defaultShortcutsSettings]);

  ShortcutsSettings _settings;

  @override
  Future<ShortcutsSettings> read() async => _settings;

  @override
  Future<void> write(ShortcutsSettings settings) async => _settings = settings;
}
