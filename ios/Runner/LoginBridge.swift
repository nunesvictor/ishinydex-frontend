import AuthenticationServices
import Flutter
import UIKit

/// A janela de login do iOS para o Dropbox (#421). O Flutter manda a URL do
/// login e o esquema do app; a janela (`ASWebAuthenticationSession`) abre por
/// cima do app e fecha quando a página de ponte do Pages navega para
/// `ishinydex://dropbox?code=…`, entregando esse endereço ao Flutter. O
/// esquema não precisa estar no Info.plist: quem o pega é a própria janela.
final class LoginBridge: NSObject, ASWebAuthenticationPresentationContextProviding {
  static var shared: LoginBridge?

  private let channel: FlutterMethodChannel
  private var session: ASWebAuthenticationSession?

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "ishinydex/login", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "authenticate" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let self,
        let arguments = call.arguments as? [String: Any],
        let raw = arguments["url"] as? String, let url = URL(string: raw),
        let scheme = arguments["scheme"] as? String
      else {
        result(FlutterError(code: "bad_arguments", message: nil, details: nil))
        return
      }
      self.authenticate(url: url, scheme: scheme, result: result)
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    shared = LoginBridge(messenger: registrar.messenger())
  }

  private func authenticate(url: URL, scheme: String, result: @escaping FlutterResult) {
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) {
      [weak self] callback, error in
      self?.session = nil
      if let callback {
        result(callback.absoluteString)
      } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
        // A pessoa fechou a janela.
        result(nil)
      } else {
        result(FlutterError(code: "failed", message: error?.localizedDescription, details: nil))
      }
    }
    session.presentationContextProvider = self
    // Guarda o login do Dropbox entre as tentativas (cookies do Safari).
    session.prefersEphemeralWebBrowserSession = false
    self.session = session
    if !session.start() {
      self.session = nil
      result(FlutterError(code: "failed", message: "session did not start", details: nil))
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    return windows.first { $0.isKeyWindow } ?? windows.first ?? ASPresentationAnchor()
  }
}
