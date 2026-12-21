import AppIntents
import Security
import SwiftUI
import WidgetKit

/// Shared presentation data only. The extension cannot read the phone's
/// Spotify credentials. The preset revision prevents a cached tile from
/// starting a different album after a change on the phone.
struct DriveFace: Codable, Sendable, Equatable {
  static let kind = "AksaraDrive"
  var preset: String?
  var revision: String = ""
  var note: String?
  var until: Date?

  func current(at date: Date) -> DriveFace {
    var face = self
    if (until ?? .distantPast) <= date {
      face.note = nil
      face.until = nil
    }
    return face
  }
  private static var query: [String: Any]? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AksaraDriveGroup") as? String,
      !group.isEmpty
    else { return nil }
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrAccessGroup as String: group,
      kSecAttrService as String: "local.aksara.phone.widget-display",
      kSecAttrAccount as String: "dashboard",
    ]
  }
  static func read() -> DriveFace {
    guard var query else { return .init() }
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let bytes = result as? Data, let face = try? JSONDecoder().decode(Self.self, from: bytes)
    else { return .init() }
    return face
  }
  #if !DRIVE_EXTENSION
    @discardableResult func publish() -> Bool {
      guard let query = Self.query, let data = try? JSONEncoder().encode(self) else { return false }
      let values: [String: Any] = [
        kSecValueData as String: data,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      ]
      var code = SecItemUpdate(query as CFDictionary, values as CFDictionary)
      if code == errSecItemNotFound {
        code = SecItemAdd(query.merging(values) { _, v in v } as CFDictionary, nil)
      }
      if code == errSecSuccess {
        WidgetCenter.shared.reloadTimelines(ofKind: Self.kind)
        return true
      }
      return false
    }
  #endif
}

enum DriveOperation: String, AppEnum {
  case previous, toggle, next, preset
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "Playback control" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [.previous: "Previous", .toggle: "Play or pause", .next: "Next", .preset: "Play favorite"]
  }
}

/// AudioPlaybackIntent runs in the containing app, including from a widget.
struct DriveIntent: AudioPlaybackIntent {
  static var title: LocalizedStringResource { "Control music" }
  static var isDiscoverable: Bool { false }
  static var openAppWhenRun: Bool { false }
  @Parameter(title: "Control") var command: DriveOperation
  @Parameter(title: "Selection") var revision: String?
  init() {}
  init(_ command: DriveOperation, revision: String? = nil) {
    self.command = command
    self.revision = revision
  }
  @MainActor func perform() async throws -> some IntentResult {
    #if DRIVE_EXTENSION
      // Audio playback actions must be routed to the containing application.
      if Bundle.main.bundleURL.pathExtension == "appex" { throw DriveExecutionError.unavailable }
    #else
      _ = await SpotifySession.phone.drive(.button(command, revision: revision))
    #endif
    return .result()
  }
  #if DRIVE_EXTENSION
    private enum DriveExecutionError: Error { case unavailable }
  #endif
}

struct DriveBackdrop: View {
  var body: some View {
    ZStack {
      Color(red: 0.052, green: 0.062, blue: 0.09)
      RadialGradient(
        colors: [Color(red: 0.1, green: 0.39, blue: 0.41).opacity(0.85), .clear],
        center: .topLeading, startRadius: 1, endRadius: 155)
      RadialGradient(
        colors: [Color(red: 0.36, green: 0.18, blue: 0.55).opacity(0.65), .clear],
        center: .bottomTrailing, startRadius: 1, endRadius: 140)
    }
  }
}

private struct DriveDisc: View {
  var body: some View {
    ZStack {
      Circle().fill(
        AngularGradient(
          colors: [.black, .gray, .black, .black, .gray, .black, .black], center: .center))
      ForEach(1...4, id: \.self) { i in
        Circle().strokeBorder(.black.opacity(0.55), lineWidth: 0.8).padding(CGFloat(i) * 1.5)
      }
      Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.7)
      AksaraMark().padding(8)
    }.frame(width: 35, height: 35).accessibilityHidden(true)
  }
}

struct DrivePad: View {
  let face: DriveFace
  @Environment(\.showsWidgetContainerBackground) private var background
  @Environment(\.widgetRenderingMode) private var rendering
  private var color: Bool { rendering == .fullColor && background }
  private var cream: Color { color ? Color(red: 1, green: 0.94, blue: 0.83) : .primary }
  private func transport(_ command: DriveOperation, _ icon: String, _ label: String) -> some View {
    let main = command == .toggle
    return Button(intent: DriveIntent(command)) {
      Image(systemName: icon)
        .font(.system(size: main ? 19 : 16, weight: .semibold))
        .foregroundStyle(main && color ? Color.black : cream)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background {
          Circle().fill(main && color ? cream : cream.opacity(main ? 0.26 : 0.1))
        }
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(label)
  }
  private var top: some View {
    HStack(spacing: 7) {
      DriveDisc()
      VStack(alignment: .leading, spacing: 2) {
        if let note = face.note {
          Text(verbatim: note).font(.subheadline.weight(.semibold)).lineLimit(2)
        } else {
          if face.preset != nil {
            Label("Play", systemImage: "play.fill").font(.caption.weight(.bold)).labelStyle(
              .titleAndIcon)
          }
          Text(verbatim: face.preset ?? "Spotify")
            .font(.headline).lineLimit(2)
          if face.preset == nil { Text("Controls").font(.caption.weight(.medium)).opacity(0.8) }
        }
      }.multilineTextAlignment(.leading).minimumScaleFactor(0.76)
      Spacer(minLength: 0)
    }.foregroundStyle(cream).frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
  }
  var body: some View {
    VStack(spacing: 6) {
      if let name = face.preset, face.note == nil {
        Button(intent: DriveIntent(.preset, revision: face.revision)) { top }
          .buttonStyle(.plain).accessibilityLabel("Play " + name)
      } else {
        top
      }
      HStack(spacing: 2) {
        transport(.previous, "backward.end.fill", "Previous")
        transport(.toggle, "playpause.fill", "Play or pause")
        transport(.next, "forward.end.fill", "Next")
      }.frame(height: 44)
    }
  }
}
