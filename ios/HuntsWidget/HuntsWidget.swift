import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// O widget das caçadas em andamento (#485). O Flutter não desenha nada aqui:
// o widget lê a cópia das caçadas que o app deixa no App Group
// (Shared/HuntsShared.swift), e o +1 soma nela e anota, como o +1 dos
// Atalhos. O app aplica as anotações quando abre.
//
// - Pequeno: uma caçada (a do +1, ou a escolhida ao editar o widget), com o
//   sprite, as odds, a contagem e o +1.
// - Médio: até três caçadas, cada uma com o seu +1.
// - Tela bloqueada: só mostra (o iOS pede para desbloquear antes de um +1).
// Tocar fora do +1 abre a caçada no modo foco (ishinydex://focus/<id>).

// MARK: - A caçada do widget

/// Uma opção ao editar o widget: "Automática" (a do +1 dos Atalhos) ou uma
/// caçada ativa.
struct WidgetHuntEntity: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hunt"
  static var defaultQuery = WidgetHuntQuery()

  /// `automaticId`: a do +1.
  let id: Int
  let title: String

  static let automaticId = -1
  static var automatic: WidgetHuntEntity {
    WidgetHuntEntity(id: automaticId, title: String(localized: "Automatic"))
  }

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct WidgetHuntQuery: EntityQuery {
  func entities(for identifiers: [Int]) async throws -> [WidgetHuntEntity] {
    all().filter { identifiers.contains($0.id) }
  }

  func suggestedEntities() async throws -> [WidgetHuntEntity] { all() }

  func defaultResult() async -> WidgetHuntEntity? { .automatic }

  private func all() -> [WidgetHuntEntity] {
    let hunts = (ShortcutsStore.snapshot?.hunts ?? []).map { hunt in
      WidgetHuntEntity(
        id: hunt.id, title: [hunt.name, hunt.game].compactMap { $0 }.joined(separator: " · "))
    }
    return [.automatic] + hunts
  }
}

struct HuntWidgetIntent: WidgetConfigurationIntent {
  static var title: LocalizedStringResource = "Hunt"
  static var description = IntentDescription(
    "Automatic: the same hunt as the Shortcuts +1 (the last one used, or the one fixed in Settings › Shortcuts and Siri)."
  )

  @Parameter(title: "Hunt") var hunt: WidgetHuntEntity?
}

/// O +1 do widget: roda na extensão, sem abrir o app.
struct WidgetAddEncounterIntent: AppIntent {
  static var title: LocalizedStringResource = "Add one to hunt"
  static var isDiscoverable = false

  @Parameter(title: "Hunt") var huntId: Int

  init() {}

  init(huntId: Int) { self.huntId = huntId }

  func perform() async throws -> some IntentResult {
    _ = ShortcutsStore.count(1, huntId: huntId)
    return .result()
  }
}

// MARK: - O que o widget mostra

struct HuntsEntry: TimelineEntry {
  enum State {
    /// Sem o App Group: instalado fora do BariStore.
    case noGroup
    /// O app ainda não mandou a cópia.
    case notOpened
    /// A cópia, com as caçadas na ordem do widget (a escolhida primeiro).
    case ready(ShortcutSnapshot, [ShortcutHunt])
  }

  let date: Date
  let state: State

  static var sample: HuntsEntry {
    let texts = ShortcutTexts(
      counted: "", noHunt: "", wait: "", continueHunt: "", found: "", hunts: "")
    let hunt = ShortcutHunt(id: 0, name: "Wailmer", count: 306, unit: "", odds: "1/274")
    let snapshot = ShortcutSnapshot(
      locale: Locale.current.identifier, defaultHunt: 0, cooldownMs: 0, vibrate: false,
      hunts: [hunt], texts: texts)
    return HuntsEntry(date: .now, state: .ready(snapshot, [hunt]))
  }

  static func current(_ configuration: HuntWidgetIntent) -> HuntsEntry {
    guard AppGroup.available else { return HuntsEntry(date: .now, state: .noGroup) }
    guard let snapshot = ShortcutsStore.snapshot else {
      return HuntsEntry(date: .now, state: .notOpened)
    }
    let chosen = configuration.hunt?.id == WidgetHuntEntity.automaticId ? nil : configuration.hunt?.id
    let first =
      ShortcutsStore.hunt(chosen, in: snapshot) ?? ShortcutsStore.hunt(nil, in: snapshot)
      ?? snapshot.hunts.first
    let ordered = (first.map { [$0] } ?? []) + snapshot.hunts.filter { $0.id != first?.id }
    return HuntsEntry(date: .now, state: .ready(snapshot, ordered))
  }
}

struct HuntsProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> HuntsEntry { .sample }

  func snapshot(for configuration: HuntWidgetIntent, in context: Context) async -> HuntsEntry {
    context.isPreview && ShortcutsStore.snapshot == nil ? .sample : .current(configuration)
  }

  /// Sem horário: o app pede para redesenhar quando a cópia muda, e o iOS
  /// redesenha depois de cada +1.
  func timeline(for configuration: HuntWidgetIntent, in context: Context) async -> Timeline<
    HuntsEntry
  > {
    Timeline(entries: [.current(configuration)], policy: .never)
  }
}

// MARK: - Desenho

extension Color {
  /// As cores do app (o tema escuro do mock; no claro, o tom escuro dele).
  static let huntAccent = Color(
    UIColor { $0.userInterfaceStyle == .dark
      ? UIColor(red: 1, green: 0.706, blue: 0.663, alpha: 1)
      : UIColor(red: 0.565, green: 0.290, blue: 0.259, alpha: 1)
    })
  static let huntOnAccent = Color(
    UIColor { $0.userInterfaceStyle == .dark
      ? UIColor(red: 0.337, green: 0.118, blue: 0.094, alpha: 1)
      : .white
    })
  static let huntSurface = Color(
    UIColor { $0.userInterfaceStyle == .dark
      ? UIColor(red: 0.122, green: 0.102, blue: 0.102, alpha: 1)
      : UIColor(red: 1, green: 0.973, blue: 0.965, alpha: 1)
    })
}

enum WidgetLinks {
  static func focus(_ hunt: ShortcutHunt) -> URL { URL(string: "ishinydex://focus/\(hunt.id)")! }
  static let hunts = URL(string: "ishinydex://hunts")!
}

/// O sprite shiny que o app deixou no App Group; sem ele, a inicial.
struct SpriteBadge: View {
  let hunt: ShortcutHunt
  let size: CGFloat

  var body: some View {
    ZStack {
      Circle().fill(Color.huntAccent.opacity(0.18))
      if let image = hunt.sprite.flatMap(ShortcutsStore.spriteFile).flatMap({
        UIImage(contentsOfFile: $0.path)
      }) {
        Image(uiImage: image).resizable().scaledToFit().padding(2)
      } else {
        Text(String(hunt.name.prefix(1)))
          .font(.system(size: size * 0.38, weight: .semibold))
          .foregroundStyle(Color.huntAccent)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

struct PlusOneButton: View {
  let hunt: ShortcutHunt
  var fullWidth = true

  var body: some View {
    Button(intent: WidgetAddEncounterIntent(huntId: hunt.id)) {
      Text("+\(max(1, hunt.step ?? 1))")
        .font(.system(size: 16, weight: .bold))
        .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 36)
        .frame(width: fullWidth ? nil : 44)
        .background(Capsule().fill(Color.huntAccent))
        .foregroundStyle(Color.huntOnAccent)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Count encounters in") + Text(" \(hunt.name)"))
  }
}

/// Pequeno: a contagem na largura toda, numa linha, à direita; o +1 embaixo.
struct SmallHuntView: View {
  let snapshot: ShortcutSnapshot
  let hunt: ShortcutHunt

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        SpriteBadge(hunt: hunt, size: 40)
        VStack(alignment: .leading, spacing: 0) {
          Text(hunt.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
          if let odds = hunt.odds {
            Text(odds).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
          }
        }
      }
      Spacer(minLength: 0)
      Text(ShortcutsStore.number(hunt.count, locale: snapshot.locale))
        .font(.system(size: 32, weight: .bold))
        .foregroundStyle(Color.huntAccent)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Spacer(minLength: 0)
      PlusOneButton(hunt: hunt)
    }
    .widgetURL(WidgetLinks.focus(hunt))
  }
}

/// Médio: até três caçadas, cada uma com o seu +1 (sem as odds).
struct MediumHuntsView: View {
  let snapshot: ShortcutSnapshot
  let hunts: [ShortcutHunt]

  var body: some View {
    VStack(spacing: 8) {
      ForEach(hunts.prefix(3), id: \.id) { hunt in
        HStack(spacing: 10) {
          Link(destination: WidgetLinks.focus(hunt)) {
            HStack(spacing: 10) {
              SpriteBadge(hunt: hunt, size: 36)
              Text(hunt.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
              Spacer(minLength: 4)
              Text(ShortcutsStore.number(hunt.count, locale: snapshot.locale))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.huntAccent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
          }
          PlusOneButton(hunt: hunt, fullWidth: false)
        }
      }
      if hunts.count < 3 { Spacer(minLength: 0) }
    }
  }
}

/// Tela bloqueada: "Wailmer · 1/274" e "306 encontros".
struct LockHuntView: View {
  let snapshot: ShortcutSnapshot
  let hunt: ShortcutHunt

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text([hunt.name, hunt.odds].compactMap { $0 }.joined(separator: " · "))
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
      Text("\(ShortcutsStore.number(hunt.count, locale: snapshot.locale)) \(hunt.unit)")
        .font(.system(size: 22, weight: .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .widgetURL(WidgetLinks.focus(hunt))
  }
}

struct MessageView: View {
  let text: String
  var link: URL? = nil

  var body: some View {
    Text(text)
      .font(.system(size: 13))
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .widgetURL(link)
  }
}

struct HuntsWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: HuntsEntry

  var body: some View {
    content.containerBackground(for: .widget) {
      family == .accessoryRectangular ? Color.clear : Color.huntSurface
    }
  }

  @ViewBuilder private var content: some View {
    switch entry.state {
    case .noGroup:
      MessageView(text: String(localized: "Install iShinyDex through BariStore and open the app once."))
    case .notOpened:
      MessageView(text: String(localized: "Open iShinyDex once first."))
    case .ready(let snapshot, let hunts):
      if let first = hunts.first {
        switch family {
        case .systemMedium: MediumHuntsView(snapshot: snapshot, hunts: hunts)
        case .accessoryRectangular: LockHuntView(snapshot: snapshot, hunt: first)
        default: SmallHuntView(snapshot: snapshot, hunt: first)
        }
      } else {
        MessageView(text: snapshot.texts.noHunt, link: WidgetLinks.hunts)
      }
    }
  }
}

// MARK: - O widget

struct HuntsWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "HuntsWidget", intent: HuntWidgetIntent.self, provider: HuntsProvider())
    { entry in
      HuntsWidgetView(entry: entry)
    }
    .configurationDisplayName(Text("Hunt"))
    .description(Text("Count encounters of a hunt in progress without opening the app."))
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

// MARK: - A Live Activity do cronômetro (#496)

/// As cores do mock: a atividade fica sobre fundo escuro nos dois temas.
private enum TimerColors {
  static let accent = Color(red: 1, green: 0.706, blue: 0.663)
  static let onAccent = Color(red: 0.337, green: 0.118, blue: 0.086)
  static let secondary = Color(red: 0.824, green: 0.776, blue: 0.769)
  static let badge = Color(red: 0.227, green: 0.204, blue: 0.251)
}

/// O sprite da caçada (o app o deixa no App Group); sem ele, a inicial.
struct TimerSprite: View {
  let attributes: HuntTimerAttributes
  let size: CGFloat

  var body: some View {
    ZStack {
      Circle().fill(TimerColors.badge)
      if let image = attributes.sprite.flatMap(ShortcutsStore.spriteFile).flatMap({
        UIImage(contentsOfFile: $0.path)
      }) {
        Image(uiImage: image).resizable().scaledToFit().padding(2)
      } else {
        Text(String(attributes.name.prefix(1)))
          .font(.system(size: size * 0.42, weight: .bold))
          .foregroundStyle(TimerColors.accent)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// Nome e "jogo · método".
struct TimerTitle: View {
  let attributes: HuntTimerAttributes

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(attributes.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
      if !attributes.subtitle.isEmpty {
        Text(attributes.subtitle).font(.system(size: 12)).foregroundStyle(TimerColors.secondary)
          .lineLimit(1)
      }
    }
  }
}

/// O total, que o iOS conta sozinho, e a sessão.
struct TimerClock: View {
  let context: ActivityViewContext<HuntTimerAttributes>
  let size: CGFloat
  var showStart = true

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(context.state.since, style: .timer)
        .font(.system(size: size, weight: .bold)).monospacedDigit()
        .foregroundStyle(TimerColors.accent).lineLimit(1)
      session.font(.system(size: 12)).foregroundStyle(TimerColors.secondary).lineLimit(1)
    }
  }

  private var session: Text {
    let base =
      Text("\(context.attributes.sessionText) ") + Text(context.state.session, style: .timer)
    guard showStart else { return base }
    return base + Text(" · \(context.attributes.sinceText) ")
      + Text(context.state.session, style: .time)
  }
}

/// Parar ali mesmo, sem abrir o app.
struct StopTimerButton: View {
  let attributes: HuntTimerAttributes
  let size: CGFloat

  var body: some View {
    Button(intent: StopHuntTimerIntent(huntId: attributes.huntId)) {
      Image(systemName: "pause.fill")
        .font(.system(size: size * 0.36, weight: .bold))
        .foregroundStyle(TimerColors.onAccent)
        .frame(width: size, height: size)
        .background(Circle().fill(TimerColors.accent))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(attributes.stopText))
  }
}

struct HuntTimerLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: HuntTimerAttributes.self) { context in
      // Tela bloqueada (e o banner, nos iPhones sem Dynamic Island).
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 10) {
          TimerSprite(attributes: context.attributes, size: 40)
          TimerTitle(attributes: context.attributes)
          Spacer(minLength: 0)
          Text("iShinyDex").font(.system(size: 12)).foregroundStyle(TimerColors.secondary)
        }
        HStack(spacing: 12) {
          TimerClock(context: context, size: 40)
          Spacer(minLength: 0)
          StopTimerButton(attributes: context.attributes, size: 56)
        }
      }
      .padding(14)
      .foregroundStyle(.white)
      .activityBackgroundTint(Color(red: 0.078, green: 0.071, blue: 0.094).opacity(0.82))
      .activitySystemActionForegroundColor(TimerColors.accent)
      .widgetURL(Self.focus(context.attributes))
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          TimerSprite(attributes: context.attributes, size: 44)
        }
        DynamicIslandExpandedRegion(.center) {
          TimerTitle(attributes: context.attributes)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack(spacing: 12) {
            TimerClock(context: context, size: 32, showStart: false)
            Spacer(minLength: 0)
            StopTimerButton(attributes: context.attributes, size: 52)
          }
        }
      } compactLeading: {
        TimerSprite(attributes: context.attributes, size: 24)
      } compactTrailing: {
        Text(context.state.since, style: .timer)
          .font(.system(size: 15, weight: .bold)).monospacedDigit()
          .foregroundStyle(TimerColors.accent)
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 72)
      } minimal: {
        TimerSprite(attributes: context.attributes, size: 24)
      }
      .widgetURL(Self.focus(context.attributes))
      .keylineTint(TimerColors.accent)
    }
  }

  /// O toque fora do botão abre a caçada no modo foco.
  static func focus(_ attributes: HuntTimerAttributes) -> URL {
    URL(string: "ishinydex://focus/\(attributes.huntId)")!
  }
}

@main
struct HuntsWidgetBundle: WidgetBundle {
  var body: some Widget {
    HuntsWidget()
    HuntTimerLiveActivity()
  }
}
