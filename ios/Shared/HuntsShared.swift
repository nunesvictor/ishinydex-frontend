import Foundation

// O que o app e o widget (#485) dividem: a cópia das caçadas que o app manda
// (#494), as anotações do que foi contado fora dele e o +1. Este arquivo
// entra nos dois alvos (Runner e HuntsWidget); o que só o app faz (o canal
// com o Dart, as ações rápidas, a vibração) fica em ShortcutsBridge.swift.

/// O espaço que o app e o widget dividem (App Group). O BariStore (como o
/// AltStore e o SideStore) registra o grupo com o ID da equipe no fim e grava
/// o nome real na chave ALTAppGroups do Info.plist de cada pacote (#340).
enum AppGroup {
  /// O grupo com que o app é compilado (Runner.entitlements).
  static let declared = "group.dev.nunesvictor.ishinydex"

  static var name: String {
    (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.first ?? declared
  }

  /// A pasta do grupo. Sem a permissão na assinatura, o iOS devolve nil
  /// (o UserDefaults(suiteName:) não serve de prova: sem a permissão, ele
  /// grava num arquivo só do app).
  static var container: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name)
  }

  static var available: Bool { container != nil }
}

/// Uma caçada como o app mandou. Sprite, odds e jogo são do widget e podem
/// faltar numa cópia de uma versão anterior.
struct ShortcutHunt: Codable {
  let id: Int
  let name: String
  var count: Int
  let unit: String
  var sprite: String?
  var odds: String?
  var game: String?
  /// O passo do +1 (#509); sem ele (snapshot antigo), 1.
  var step: Int?
}

/// Os textos, já no idioma do app.
struct ShortcutTexts: Codable {
  let counted: String
  let noHunt: String
  let wait: String
  let continueHunt: String
  let found: String
  let hunts: String
  /// Os da Live Activity (#496); faltam numa cópia de uma versão anterior.
  var timerSession: String?
  var timerSince: String?
  var stopTimer: String?

  enum CodingKeys: String, CodingKey {
    case counted, noHunt, wait, found, hunts, timerSession, timerSince, stopTimer
    case continueHunt = "continue"
  }
}

/// A cópia que o app manda (ShortcutsSnapshot.toJson, no Dart).
struct ShortcutSnapshot: Codable {
  let locale: String
  let defaultHunt: Int?
  let cooldownMs: Int
  let vibrate: Bool
  var hunts: [ShortcutHunt]
  let texts: ShortcutTexts
  /// O cronômetro que corre, para a Live Activity (#496).
  var timer: ShortcutTimer?
}

/// O cronômetro de uma caçada por tempo (#496). Os horários em segundos
/// desde 1970: [since] é o começo da contagem total, [session] o desta
/// sessão.
struct ShortcutTimer: Codable {
  let id: Int
  let name: String
  var sprite: String?
  let subtitle: String
  let since: Double
  let session: Double
}

/// O resultado de um +1 (ou −1): o que a Siri diz, se a contagem mudou e se
/// é para vibrar. Quem chamou decide o resto (o app avisa o Dart; o widget
/// só se redesenha).
struct CountOutcome {
  let message: String
  let changed: Bool
  let vibrate: Bool
}

/// O que fica guardado: no App Group, quando há; senão, só no app.
enum ShortcutsStore {
  static var defaults: UserDefaults {
    AppGroup.available ? UserDefaults(suiteName: AppGroup.name) ?? .standard : .standard
  }

  private static let snapshotKey = "shortcuts.snapshot"
  private static let deltasKey = "shortcuts.deltas"
  private static let launchKey = "shortcuts.launch"
  private static let lastTapKey = "shortcuts.lastTap"
  private static let tapsKey = "shortcuts.taps"
  private static let stopsKey = "shortcuts.stops"
  private static let stoppedSessionKey = "shortcuts.stoppedSession"

  static var snapshot: ShortcutSnapshot? {
    get {
      defaults.data(forKey: snapshotKey).flatMap {
        try? JSONDecoder().decode(ShortcutSnapshot.self, from: $0)
      }
    }
    set {
      defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: snapshotKey)
    }
  }

  /// O que foi somado em cada caçada desde o último "take" (id → soma).
  static var deltas: [String: Int] {
    get { defaults.dictionary(forKey: deltasKey) as? [String: Int] ?? [:] }
    set { defaults.set(newValue, forKey: deltasKey) }
  }

  /// Cada toque desde o último "take", com o horário (#508): [id, segundos
  /// desde 1970, quanto somou]. A soma por caçada também fica em [deltas].
  static var taps: [[Double]] {
    get { defaults.array(forKey: tapsKey) as? [[Double]] ?? [] }
    set { defaults.set(newValue, forKey: tapsKey) }
  }

  /// As paradas do cronômetro pela Live Activity (#496): [id, segundos
  /// desde 1970].
  static var stops: [[Double]] {
    get { defaults.array(forKey: stopsKey) as? [[Double]] ?? [] }
    set { defaults.set(newValue, forKey: stopsKey) }
  }

  /// O começo da sessão parada pela Live Activity, para não a recomeçar.
  static var stoppedSession: Double? {
    get { defaults.object(forKey: stoppedSessionKey) as? Double }
    set { defaults.set(newValue, forKey: stoppedSessionKey) }
  }

  /// O que abrir: "hunts", "focus:<id>" ou "found:<id>".
  static var launch: String? {
    get { defaults.string(forKey: launchKey) }
    set { defaults.set(newValue, forKey: launchKey) }
  }

  private static var lastTap: Date? {
    get { defaults.object(forKey: lastTapKey) as? Date }
    set { defaults.set(newValue, forKey: lastTapKey) }
  }

  /// A v2.34.0 guardava tudo no UserDefaults do app. Com o App Group, o
  /// que ficou lá (contagens que o app ainda não pegou) passa para o grupo.
  static func moveToGroup() {
    guard AppGroup.available, let group = UserDefaults(suiteName: AppGroup.name) else { return }
    let old = UserDefaults.standard
    if let pending = old.dictionary(forKey: deltasKey) as? [String: Int], !pending.isEmpty {
      var merged = group.dictionary(forKey: deltasKey) as? [String: Int] ?? [:]
      for (id, delta) in pending { merged[id, default: 0] += delta }
      group.set(merged, forKey: deltasKey)
    }
    if let launch = old.string(forKey: launchKey) { group.set(launch, forKey: launchKey) }
    for key in [snapshotKey, deltasKey, launchKey, lastTapKey, tapsKey] {
      old.removeObject(forKey: key)
    }
  }

  /// A caçada [huntId] ou, sem ela, a do +1.
  static func hunt(_ huntId: Int?, in snapshot: ShortcutSnapshot) -> ShortcutHunt? {
    guard let id = huntId ?? snapshot.defaultHunt else { return nil }
    return snapshot.hunts.first { $0.id == id }
  }

  /// Soma [delta] (+1, −1, ou 0 para só ver) na caçada [huntId] (sem ela,
  /// a do +1).
  static func count(_ delta: Int, huntId: Int?) -> CountOutcome {
    guard var snapshot = snapshot else {
      return CountOutcome(
        message: String(localized: "Open iShinyDex once first."), changed: false, vibrate: false)
    }
    guard
      let id = hunt(huntId, in: snapshot)?.id,
      let index = snapshot.hunts.firstIndex(where: { $0.id == id })
    else { return CountOutcome(message: snapshot.texts.noHunt, changed: false, vibrate: false) }
    // O intervalo no +1 (#473): o toque duplo nas costas não conta duas vezes.
    let now = Date()
    if delta > 0, snapshot.cooldownMs > 0, let last = lastTap,
      now.timeIntervalSince(last) * 1000 < Double(snapshot.cooldownMs)
    {
      return CountOutcome(message: snapshot.texts.wait, changed: false, vibrate: false)
    }
    let hunt = snapshot.hunts[index]
    // O passo (#509): o +1 soma a rodada inteira, e o −1 tira o mesmo tanto.
    let applied = max(0, hunt.count + delta * max(1, hunt.step ?? 1)) - hunt.count
    if applied != 0 {
      snapshot.hunts[index].count += applied
      var pending = deltas
      pending[String(id), default: 0] += applied
      deltas = pending
      taps.append([Double(id), now.timeIntervalSince1970, Double(applied)])
      self.snapshot = snapshot
    }
    if delta > 0 { lastTap = now }
    return CountOutcome(
      message: text(snapshot.texts.counted, snapshot.hunts[index], locale: snapshot.locale),
      changed: applied != 0, vibrate: delta > 0 && snapshot.vibrate)
  }

  static func text(_ template: String, _ hunt: ShortcutHunt, locale: String) -> String {
    template
      .replacingOccurrences(of: "{name}", with: hunt.name)
      .replacingOccurrences(of: "{count}", with: number(hunt.count, locale: locale))
      .replacingOccurrences(of: "{unit}", with: hunt.unit)
  }

  static func number(_ value: Int, locale: String) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: locale)
    return formatter.string(from: NSNumber(value: value)) ?? String(value)
  }

  /// A pasta dos sprites que o app baixa para o widget.
  static var spritesFolder: URL? { AppGroup.container?.appendingPathComponent("sprites") }

  /// Onde fica o sprite de um endereço (o caminho dele, sem barras).
  static func spriteFile(_ address: String) -> URL? {
    guard let path = URL(string: address)?.path, !path.isEmpty else { return nil }
    return spritesFolder?.appendingPathComponent(
      path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        .replacingOccurrences(of: "/", with: "_"))
  }
}
