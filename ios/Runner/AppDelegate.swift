import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // O sync em segundo plano (#500): BackgroundSyncBridge.swift.
    BackgroundSyncBridge.registerTask()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Os Atalhos e as ações rápidas (#494, #498): ShortcutsBridge.swift.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ShortcutsBridge") {
      ShortcutsBridge.register(with: registrar)
    }
    // O "Abrir com" (#499): FilesBridge.swift.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FilesBridge") {
      FilesBridge.register(with: registrar)
    }
    // O login do Dropbox na janela do iOS (#421): LoginBridge.swift.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LoginBridge") {
      LoginBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BackgroundSyncBridge") {
      BackgroundSyncBridge.register(with: registrar)
    }
    // A busca do iPhone (#501): SpotlightBridge.swift.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SpotlightBridge") {
      SpotlightBridge.register(with: registrar)
    }
  }
}
