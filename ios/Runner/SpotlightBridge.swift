import CoreSpotlight
import CryptoKit
import Flutter
import UniformTypeIdentifiers

/// A busca do iPhone (#501): as formas do catálogo no índice do Spotlight.
///
/// O Dart manda a lista inteira pelo canal "ishinydex/spotlight" quando
/// ela muda (o catálogo, as formas da pessoa, as caçadas, o idioma). Aqui,
/// o índice só é refeito se a lista for outra: o resumo (SHA-256) da última
/// que entrou fica guardado, e uma abertura do app com tudo igual não mexe
/// em nada.
///
/// O toque num resultado abre o app com um `NSUserActivity` cujo
/// identificador é o do item (`form:<id>`); a cena entrega isso ao Dart
/// pelo caminho das ações rápidas (ShortcutsBridge.swift).
enum SpotlightBridge {
  private static let domain = "forms"
  private static let digestKey = "spotlight.digest"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ishinydex/spotlight", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      guard call.method == "replace" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let entries = call.arguments as? [[String: Any]],
        let data = try? JSONSerialization.data(withJSONObject: entries, options: [.sortedKeys])
      else {
        result(FlutterError(code: "bad_entries", message: nil, details: nil))
        return
      }
      let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      replace(entries, digest: digest)
      result(nil)
    }
  }

  private static func replace(_ entries: [[String: Any]], digest: String) {
    let defaults = UserDefaults.standard
    guard defaults.string(forKey: digestKey) != digest else { return }
    let items = entries.compactMap { entry -> CSSearchableItem? in
      guard let id = entry["id"] as? String, let title = entry["title"] as? String else {
        return nil
      }
      let attributes = CSSearchableItemAttributeSet(contentType: .content)
      attributes.title = title
      attributes.contentDescription = entry["subtitle"] as? String
      attributes.keywords = entry["keywords"] as? [String]
      return CSSearchableItem(
        uniqueIdentifier: id, domainIdentifier: domain, attributeSet: attributes)
    }
    let searchIndex = CSSearchableIndex.default()
    // Troca tudo: uma forma que saiu do catálogo sai da busca também.
    searchIndex.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
      searchIndex.indexSearchableItems(items) { error in
        // Se falhar, o resumo fica o antigo e a próxima abertura tenta de novo.
        if error == nil { defaults.set(digest, forKey: digestKey) }
      }
    }
  }

  /// O que abrir para um toque num resultado: `form:<id>`; outra atividade,
  /// nada.
  static func launch(for activity: NSUserActivity) -> String? {
    guard
      activity.activityType == CSSearchableItemActionType,
      let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
      id.hasPrefix("form:")
    else { return nil }
    return id
  }
}
