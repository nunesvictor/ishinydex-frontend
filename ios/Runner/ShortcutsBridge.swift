import AppIntents
import Flutter
import UIKit
import WidgetKit

// Os Atalhos (#494) e as ações rápidas do ícone (#498).
//
// O iOS roda as ações dos Atalhos (Siri, Botão de Ação, toque nas costas)
// sem abrir o app, e aí o Flutter não está rodando. Por isso o app manda
// para cá uma cópia do que é preciso (as caçadas ativas, a do +1, os
// textos no idioma dele), e daqui se anota o que foi feito. Quando o app
// abre ou volta para a frente, o Dart pega as anotações ("take") e aplica
// pelo caminho de sempre. O lado Dart está em lib/features/shortcuts.

/// O que só o app faz com a cópia: as ações rápidas, os sprites do widget
/// e o aviso ao Dart. O resto (a cópia, as anotações, o +1) está em
/// Shared/HuntsShared.swift, que o widget (#485) também usa.
extension ShortcutsStore {
  /// A cópia nova do app. O que foi somado fora dele e o app ainda não
  /// pegou continua valendo nas contagens.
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
    reloadWidgets()
    keepSprites(of: snapshot)
    if #available(iOS 17.0, *) { HuntTimerActivities.sync(snapshot) }
  }

  /// Entrega as anotações ao app e as apaga.
  static func take() -> [String: Any] {
    let taken: [String: Any] = [
      "deltas": deltas, "taps": taps, "launch": launch ?? NSNull(), "stops": stops,
    ]
    deltas = [:]
    taps = []
    stops = []
    launch = nil
    return taken
  }

  /// O +1 (ou −1) dos Atalhos, que roda no app: com a vibração, as ações
  /// rápidas, o widget e o aviso ao Dart. Devolve o que a Siri diz.
  static func countInApp(_ delta: Int, huntId: Int?) -> String {
    let outcome = count(delta, huntId: huntId)
    if outcome.changed {
      updateQuickActions()
      reloadWidgets()
      ShortcutsBridge.shared?.notifyChanged()
    }
    if outcome.vibrate {
      UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    return outcome.message
  }

  static func reloadWidgets() {
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Os sprites das caçadas ativas, na pasta do App Group, para o widget
  /// (que não deve baixar nada). Reduzidos, porque o widget tem pouca
  /// memória; os de caçadas que acabaram saem.
  static func keepSprites(of snapshot: ShortcutSnapshot) {
    guard let folder = spritesFolder else { return }
    let files = FileManager.default
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    // O da Live Activity (#496) também: a caçada por tempo não está em hunts.
    let addresses = snapshot.hunts.compactMap(\.sprite) + [snapshot.timer?.sprite].compactMap { $0 }
    let wanted = addresses.compactMap { address in spriteFile(address).map { (address, $0) } }
    let names = Set(wanted.map { $0.1.lastPathComponent })
    for old in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    where !names.contains(old.lastPathComponent) {
      try? files.removeItem(at: old)
    }
    for (address, file) in wanted where !files.fileExists(atPath: file.path) {
      guard let url = URL(string: address) else { continue }
      URLSession.shared.dataTask(with: url) { data, _, _ in
        guard let data, let image = UIImage(data: data) else { return }
        let side: CGFloat = 120
        let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).pngData {
          _ in image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        try? small.write(to: file, options: .atomic)
        reloadWidgets()
      }.resume()
    }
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
      if let hunt = hunt(nil, in: snapshot) {
        items.append(
          UIApplicationShortcutItem(
            type: "focus:\(hunt.id)", localizedTitle: snapshot.texts.continueHunt,
            localizedSubtitle: "\(hunt.name) · \(number(hunt.count, locale: snapshot.locale))",
            icon: UIApplicationShortcutIcon(systemImageName: "play.circle"), userInfo: nil))
        items.append(
          UIApplicationShortcutItem(
            type: "found:\(hunt.id)", localizedTitle: snapshot.texts.found,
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

  /// O que abrir para um endereço do widget: `ishinydex://focus/<id>` (a
  /// caçada no modo foco) ou `ishinydex://hunts` (a lista).
  static func widgetLaunch(for url: URL) -> String? {
    guard url.scheme == "ishinydex" else { return nil }
    switch url.host {
    case "focus":
      return Int(url.lastPathComponent).map { "focus:\($0)" } ?? "hunts"
    case "hunts":
      return "hunts"
    default:
      return nil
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
    ShortcutsStore.moveToGroup()
    let bridge = ShortcutsBridge(messenger: registrar.messenger())
    registrar.addSceneDelegate(bridge)
    shared = bridge
    // O botão de parar da Live Activity (#496) roda no app: avisa o Dart.
    if #available(iOS 17.0, *) {
      NotificationCenter.default.addObserver(
        forName: HuntTimerActivities.stopped, object: nil, queue: .main
      ) { _ in bridge.notifyChanged() }
    }
  }

  /// Avisa o Dart de que há anotações (com o app aberto, ele pega na hora).
  func notifyChanged() {
    DispatchQueue.main.async { self.channel.invokeMethod("changed", arguments: nil) }
  }

  /// O app aberto por uma ação rápida, por um toque no widget ou num
  /// resultado do Spotlight (#501).
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    let launch =
      connectionOptions?.shortcutItem?.type
      ?? connectionOptions?.urlContexts.first.flatMap { ShortcutsStore.widgetLaunch(for: $0.url) }
      ?? connectionOptions?.userActivities.lazy.compactMap(SpotlightBridge.launch(for:)).first
    guard let launch else { return false }
    ShortcutsStore.launch = launch
    notifyChanged()
    return true
  }

  /// Um toque no widget com o app em segundo plano.
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    guard let launch = URLContexts.first.flatMap({ ShortcutsStore.widgetLaunch(for: $0.url) }) else {
      return false
    }
    ShortcutsStore.launch = launch
    notifyChanged()
    return true
  }

  /// Um resultado do Spotlight com o app em segundo plano (#501).
  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
    guard let launch = SpotlightBridge.launch(for: userActivity) else { return false }
    ShortcutsStore.launch = launch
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
    let message = ShortcutsStore.countInApp(1, huntId: hunt?.id)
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
    let message = ShortcutsStore.countInApp(-1, huntId: hunt?.id)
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
    let message = ShortcutsStore.countInApp(0, huntId: hunt?.id)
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
