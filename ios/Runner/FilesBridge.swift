import Flutter
import UIKit

/// Os arquivos abertos com o iShinyDex pelo "Abrir com" (#499): tocar no
/// arquivo de dados no app Arquivos, num anexo ou no Dropbox e escolher o
/// app. O Swift lê o arquivo e guarda até o Flutter pedir (`take`), porque
/// com o app fechado ele chega antes de o Flutter estar pronto; com o app
/// aberto, avisa (`opened`). O Flutter mostra a confirmação da importação.
final class FilesBridge: NSObject, FlutterSceneLifeCycleDelegate {
  static var shared: FilesBridge?

  private let channel: FlutterMethodChannel
  private var pending: [String: Any]?

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "ishinydex/files", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "take":
        result(self?.pending)
        self?.pending = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let bridge = FilesBridge(messenger: registrar.messenger())
    registrar.addSceneDelegate(bridge)
    shared = bridge
  }

  /// O app aberto (do zero) por um arquivo.
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let url = connectionOptions?.urlContexts.first?.url, url.isFileURL else { return false }
    receive(url)
    return true
  }

  /// Um arquivo com o app em segundo plano ou aberto.
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    guard let url = URLContexts.first?.url, url.isFileURL else { return false }
    receive(url)
    return true
  }

  private func receive(_ url: URL) {
    // Aberto "no lugar" (LSSupportsOpeningDocumentsInPlace), o arquivo é de
    // outro app: só dá para ler pedindo acesso a ele.
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { return }
    pending = ["name": url.lastPathComponent, "bytes": FlutterStandardTypedData(bytes: data)]
    // Uma cópia que o iOS pôs na pasta Inbox do app não precisa ficar lá.
    if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
    DispatchQueue.main.async { self.channel.invokeMethod("opened", arguments: nil) }
  }
}
