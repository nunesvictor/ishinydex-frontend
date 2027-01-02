import BackgroundTasks
import Flutter
import UIKit

// O sync do Dropbox em segundo plano (#500).
//
// Ao ir para o fundo, o app pede ao iOS uma BGAppRefreshTask para daqui a
// uma hora ou mais. Quando o iOS acha bom (depende de bateria, rede e de
// quanto o app é usado), ele acorda o app em segundo plano, e esta ponte
// pede ao Dart um sync ("sync") pelo canal. O Dart responde se deu certo, e
// a tarefa termina. Se o iOS fechou o app, ele o abre em segundo plano: o
// Dart sobe do zero e, quando está pronto ("ready"), roda o pedido que
// ficou esperando. O lado Dart está em lib/features/sync/data.
final class BackgroundSyncBridge {
  /// Também em BGTaskSchedulerPermittedIdentifiers, no Info.plist.
  static let identifier = "dev.nunesvictor.ishinydex.sync"

  private static var shared: BackgroundSyncBridge?
  /// O pedido que chegou antes de o Dart ficar pronto.
  private static var pending: BGAppRefreshTask?
  /// A tarefa em andamento: terminar duas vezes é erro para o iOS.
  private static var current: BGAppRefreshTask?

  private let channel: FlutterMethodChannel
  private var ready = false

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "ishinydex/background_sync", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "ready", let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.ready = true
      if let task = BackgroundSyncBridge.pending {
        BackgroundSyncBridge.pending = nil
        self.run(task)
      }
      result(nil)
    }
  }

  /// No didFinishLaunching (o iOS exige o registro antes de ele terminar).
  static func registerTask() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
      guard let task = task as? BGAppRefreshTask else {
        task.setTaskCompleted(success: false)
        return
      }
      handle(task)
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { _ in
      schedule()
    }
  }

  /// O canal, quando o motor do Flutter sobe.
  static func register(with registrar: FlutterPluginRegistrar) {
    shared = BackgroundSyncBridge(messenger: registrar.messenger())
  }

  /// Pede a próxima vez (o iOS guarda um pedido por identificador).
  static func schedule() {
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
    try? BGTaskScheduler.shared.submit(request)
  }

  private static func handle(_ task: BGAppRefreshTask) {
    schedule()
    current = task
    task.expirationHandler = { finish(task, success: false) }
    if let bridge = shared, bridge.ready {
      bridge.run(task)
    } else {
      pending = task
    }
  }

  private func run(_ task: BGAppRefreshTask) {
    channel.invokeMethod("sync", arguments: nil) { result in
      BackgroundSyncBridge.finish(task, success: (result as? Bool) ?? false)
    }
  }

  private static func finish(_ task: BGAppRefreshTask, success: Bool) {
    if pending === task { pending = nil }
    guard current === task else { return }
    current = nil
    task.setTaskCompleted(success: success)
  }
}
