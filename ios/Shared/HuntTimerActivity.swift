import ActivityKit
import AppIntents
import Foundation

// A Live Activity do cronômetro (#496): só nas caçadas por tempo. Enquanto
// o cronômetro corre, ele aparece na tela bloqueada e na Dynamic Island,
// com um botão de parar.
//
// O app manda o cronômetro que corre junto da cópia dos Atalhos
// (ShortcutSnapshot.timer); ao receber a cópia, ele começa, mantém ou
// encerra a atividade (HuntTimerActivities.sync). O relógio corre pelo
// próprio iOS (Text com estilo .timer), sem o app atualizar nada. O botão
// de parar anota a parada com o horário, como os +1 do widget, e o Dart a
// aplica quando pega as anotações.
//
// Este arquivo entra nos dois alvos: o widget desenha a atividade (em
// HuntsWidget.swift) e o app roda o botão (um LiveActivityIntent roda no
// processo do app).

/// O que não muda enquanto a atividade dura: a caçada e os textos, no
/// idioma do app.
struct HuntTimerAttributes: ActivityAttributes {
  /// O que pode mudar: o começo da contagem total (o agora menos o tempo
  /// somado antes) e o desta sessão.
  struct ContentState: Codable, Hashable {
    var since: Date
    var session: Date
  }

  let huntId: Int
  let name: String
  let subtitle: String
  let sprite: String?
  let sessionText: String
  let sinceText: String
  let stopText: String
}

/// O botão de parar da atividade. Sem abrir o app: anota a parada e
/// encerra a atividade.
@available(iOS 17.0, *)
struct StopHuntTimerIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Stop the hunt timer"
  static var isDiscoverable = false

  @Parameter(title: "Hunt") var huntId: Int

  init() {}

  init(huntId: Int) { self.huntId = huntId }

  func perform() async throws -> some IntentResult {
    let now = Date()
    ShortcutsStore.stops.append([Double(huntId), now.timeIntervalSince1970])
    if let timer = ShortcutsStore.snapshot?.timer, timer.id == huntId {
      // Uma cópia antiga que chegue antes de o Dart aplicar a parada não
      // recomeça a atividade desta sessão.
      ShortcutsStore.stoppedSession = timer.session
    }
    await HuntTimerActivities.endAll()
    NotificationCenter.default.post(name: HuntTimerActivities.stopped, object: nil)
    return .result()
  }
}

@available(iOS 17.0, *)
enum HuntTimerActivities {
  /// Avisa o app (se ele está rodando) de que há uma parada para o Dart.
  static let stopped = Notification.Name("dev.nunesvictor.ishinydex.timerStopped")

  /// Deixa a atividade como a cópia diz: uma, do cronômetro que corre, ou
  /// nenhuma.
  static func sync(_ snapshot: ShortcutSnapshot) {
    var timer = snapshot.timer
    if let current = timer, current.session == ShortcutsStore.stoppedSession { timer = nil }
    Task {
      let running = Activity<HuntTimerAttributes>.activities
      guard let timer, ActivityAuthorizationInfo().areActivitiesEnabled else {
        for activity in running { await activity.end(nil, dismissalPolicy: .immediate) }
        return
      }
      let state = HuntTimerAttributes.ContentState(
        since: Date(timeIntervalSince1970: timer.since),
        session: Date(timeIntervalSince1970: timer.session))
      let content = ActivityContent(state: state, staleDate: nil)
      var kept = false
      for activity in running {
        if !kept, activity.attributes.huntId == timer.id, activity.activityState == .active {
          kept = true
          if activity.content.state != state { await activity.update(content) }
        } else {
          await activity.end(nil, dismissalPolicy: .immediate)
        }
      }
      guard !kept else { return }
      let attributes = HuntTimerAttributes(
        huntId: timer.id, name: timer.name, subtitle: timer.subtitle, sprite: timer.sprite,
        sessionText: snapshot.texts.timerSession ?? "this session",
        sinceText: snapshot.texts.timerSince ?? "since",
        stopText: snapshot.texts.stopTimer ?? "Stop the timer")
      // Só com o app na frente: é quando a cópia chega.
      _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    }
  }

  static func endAll() async {
    for activity in Activity<HuntTimerAttributes>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }
}
