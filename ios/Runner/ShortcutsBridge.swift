import AppIntents
import Flutter
import UIKit

// Os Atalhos (#494) e as ações rápidas do ícone (#498).
//
// O iOS roda as ações dos Atalhos (Siri, Botão de Ação, toque nas costas)
// sem abrir o app, e aí o Flutter não está rodando. Por isso o app manda
// para cá uma cópia do que é preciso (as caçadas ativas, a do +1, os
// textos no idioma dele), e daqui se anota o que foi feito. Quando o app
// abre ou volta para a frente, o Dart pega as anotações ("take") e aplica
// pelo caminho de sempre. O lado Dart está em lib/features/shortcuts.

/// Uma caçada como o app mandou.
struct ShortcutHunt: Codable {
  let id: Int
  let name: String
  var count: Int
  let unit: String
}

/// Os textos, já no idioma do app.
struct ShortcutTexts: Codable {
  let counted: String
  let noHunt: String
  let wait: String
  let continueHunt: String
  let found: String
  let hunts: String

  enum CodingKeys: String, CodingKey {
    case counted, noHunt, wait, found, hunts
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
}

/// O que fica guardado no aparelho, no UserDefaults do app.
enum ShortcutsStore {
  private static let defaults = UserDefaults.standard
  private static let snapshotKey = "shortcuts.snapshot"
  private static let deltasKey = "shortcuts.deltas"
  private static let launchKey = "shortcuts.launch"
  private static let lastTapKey = "shortcuts.lastTap"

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

  /// O que abrir: "hunts", "focus:<id>" ou "found:<id>".
  static var launch: String? {
    get { defaults.string(forKey: launchKey) }
    set { defaults.set(newValue, forKey: launchKey) }
  }

  private static var lastTap: Date? {
    get { defaults.object(forKey: lastTapKey) as? Date }
    set { defaults.set(newValue, forKey: lastTapKey) }
  }

  /// A cópia nova do app. O que foi somado aqui e o app ainda não pegou
  /// continua valendo nas contagens.
  static func publish(_ received: ShortcutSnapshot) {
    var snapshot = received
    let pending = deltas
    for index in snapshot.hunts.indices {
      if let delta = pending[String(snapshot.hunts[index].id)] {
        snapshot.hunts[index].count = max(0, snapshot.hunts[index].count + delta)
      }
    }
    self.snapshot = snapshot
    updateQuickActions()
  }

  /// Entrega as anotações ao app e as apaga.
  static func take() -> [String: Any] {
    let taken: [String: Any] = ["deltas": deltas, "launch": launch ?? NSNull()]
    deltas = [:]
    launch = nil
    return taken
  }

  /// Soma [delta] (+1, −1, ou 0 para só ver) na caçada [huntId] (sem ela,
  /// a do +1) e devolve o que a Siri diz.
  static func count(_ delta: Int, huntId: Int?) -> String {
    guard var snapshot = snapshot else {
      return String(localized: "Open iShinyDex once first.")
    }
    guard
      let id = huntId ?? snapshot.defaultHunt,
      let index = snapshot.hunts.firstIndex(where: { $0.id == id })
    else { return snapshot.texts.noHunt }
    // O intervalo no +1 (#473): o toque duplo nas costas não conta duas vezes.
    let now = Date()
    if delta > 0, snapshot.cooldownMs > 0, let last = lastTap,
      now.timeIntervalSince(last) * 1000 < Double(snapshot.cooldownMs)
    {
      return snapshot.texts.wait
    }
    let hunt = snapshot.hunts[index]
    let applied = max(0, hunt.count + delta) - hunt.count
    if applied != 0 {
      snapshot.hunts[index].count += applied
      var pending = deltas
      pending[String(id), default: 0] += applied
      deltas = pending
      self.snapshot = snapshot
      updateQuickActions()
      ShortcutsBridge.shared?.notifyChanged()
    }
    if delta > 0 {
      lastTap = now
      if snapshot.vibrate {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
      }
    }
    return text(snapshot.texts.counted, snapshot.hunts[index], locale: snapshot.locale)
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

  /// As ações rápidas do ícone (#498): continuar a caçada do +1 e o
  /// "Encontrei!" dela, e a lista de caçadas.
  static func updateQuickActions() {
    let snapshot = self.snapshot
    DispatchQueue.main.async {
      guard let snapshot else {
        UIApplication.shared.shortcutItems = []
        return
      }
      var items: [UIApplicationShortcutItem] = []
      if let id = snapshot.defaultHunt,
        let hunt = snapshot.hunts.first(where: { $0.id == id })
      {
        items.append(
          UIApplicationShortcutItem(
            type: "focus:\(id)", localizedTitle: snapshot.texts.continueHunt,
            localizedSubtitle: "\(hunt.name) · \(number(hunt.count, locale: snapshot.locale))",
            icon: UIApplicationShortcutIcon(systemImageName: "play.circle"), userInfo: nil))
        items.append(
          UIApplicationShortcutItem(
            type: "found:\(id)", localizedTitle: snapshot.texts.found,
            localizedSubtitle: hunt.name,
            icon: UIApplicationShortcutIcon(systemImageName: "sparkles"), userInfo: nil))
      }
      items.append(
        UIApplicationShortcutItem(
          type: "hunts", localizedTitle: snapshot.texts.hunts, localizedSubtitle: nil,
          icon: UIApplicationShortcutIcon(systemImageName: "list.bullet"), userInfo: nil))
      UIApplication.shared.shortcutItems = items
    }
  }
}

/// O canal com o Dart ("ishinydex/shortcuts") e as ações rápidas, que
/// chegam pela cena.
final class ShortcutsBridge: NSObject, FlutterSceneLifeCycleDelegate {
  static var shared: ShortcutsBridge?

  private let channel: FlutterMethodChannel

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "ishinydex/shortcuts", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "publish":
        guard
          let arguments = call.arguments,
          let data = try? JSONSerialization.data(withJSONObject: arguments),
          let snapshot = try? JSONDecoder().decode(ShortcutSnapshot.self, from: data)
        else {
          result(FlutterError(code: "bad_snapshot", message: nil, details: nil))
          return
        }
        ShortcutsStore.publish(snapshot)
        result(nil)
      case "take":
        result(ShortcutsStore.take())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let bridge = ShortcutsBridge(messenger: registrar.messenger())
    registrar.addSceneDelegate(bridge)
    shared = bridge
  }

  /// Avisa o Dart de que há anotações (com o app aberto, ele pega na hora).
  func notifyChanged() {
    DispatchQueue.main.async { self.channel.invokeMethod("changed", arguments: nil) }
  }

  /// O app aberto por uma ação rápida.
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let item = connectionOptions?.shortcutItem else { return false }
    ShortcutsStore.launch = item.type
    notifyChanged()
    return true
  }

  /// Uma ação rápida com o app em segundo plano.
  func windowScene(
    _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    ShortcutsStore.launch = shortcutItem.type
    notifyChanged()
    completionHandler(true)
    return true
  }
}

// MARK: - App Intents (iOS 16+)

/// Uma caçada ativa, para escolher no app Atalhos.
@available(iOS 16.0, *)
struct HuntEntity: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hunt"
  static var defaultQuery = HuntQuery()

  let id: Int
  let name: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

@available(iOS 16.0, *)
struct HuntQuery: EntityQuery {
  func entities(for identifiers: [Int]) async throws -> [HuntEntity] {
    all().filter { identifiers.contains($0.id) }
  }

  func suggestedEntities() async throws -> [HuntEntity] { all() }

  private func all() -> [HuntEntity] {
    (ShortcutsStore.snapshot?.hunts ?? []).map { HuntEntity(id: $0.id, name: $0.name) }
  }
}

@available(iOS 16.0, *)
struct AddEncounterIntent: AppIntent {
  static var title: LocalizedStringResource = "Add one to hunt"
  static var description = IntentDescription(
    "Adds one encounter without opening the app. Without a hunt, the one chosen in the app.")
  static var openAppWhenRun = false

  @Parameter(title: "Hunt") var hunt: HuntEntity?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let message = ShortcutsStore.count(1, huntId: hunt?.id)
    return .result(dialog: "\(message)")
  }
}

@available(iOS 16.0, *)
struct RemoveEncounterIntent: AppIntent {
  static var title: LocalizedStringResource = "Remove one from hunt"
  static var openAppWhenRun = false

  @Parameter(title: "Hunt") var hunt: HuntEntity?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let message = ShortcutsStore.count(-1, huntId: hunt?.id)
    return .result(dialog: "\(message)")
  }
}

@available(iOS 16.0, *)
struct HuntCountIntent: AppIntent {
  static var title: LocalizedStringResource = "Hunt count"
  static var openAppWhenRun = false

  @Parameter(title: "Hunt") var hunt: HuntEntity?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let message = ShortcutsStore.count(0, huntId: hunt?.id)
    return .result(dialog: "\(message)")
  }
}

@available(iOS 16.0, *)
struct OpenHuntIntent: AppIntent {
  static var title: LocalizedStringResource = "Open hunt in focus mode"
  static var openAppWhenRun = true

  @Parameter(title: "Hunt") var hunt: HuntEntity?

  @MainActor
  func perform() async throws -> some IntentResult {
    if let id = hunt?.id ?? ShortcutsStore.snapshot?.defaultHunt {
      ShortcutsStore.launch = "focus:\(id)"
    } else {
      ShortcutsStore.launch = "hunts"
    }
    ShortcutsBridge.shared?.notifyChanged()
    return .result()
  }
}

/// As frases da Siri (traduzidas em pt-BR.lproj/AppShortcuts.strings).
@available(iOS 16.0, *)
struct IShinyDexShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AddEncounterIntent(),
      phrases: ["Add one in \(.applicationName)", "Count one in \(.applicationName)"])
    AppShortcut(
      intent: HuntCountIntent(),
      phrases: ["Hunt count in \(.applicationName)"])
  }
}
