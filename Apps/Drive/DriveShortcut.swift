import AppIntents
import Foundation

/// The shortcut takes no account IDs, device IDs, or music titles from Siri.
/// A fresh copy of the local preference is resolved in the phone app.
struct StartDriveIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Start Drive"
  static let description = IntentDescription(
    "Play your CarPlay favorite or resume Spotify on your car player.")
  static var openAppWhenRun: Bool { false }

  @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
    let result = await SpotifySession.phone.drive(.start)
    return .result(dialog: "\(result.speech)")
  }
}

struct DriveShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: StartDriveIntent(),
      phrases: [
        "Drive with \(.applicationName)",
        "Start my drive with \(.applicationName)",
        "Play my driving music with \(.applicationName)",
      ],
      shortTitle: "Start Drive", systemImageName: "car.fill")
  }
}

enum DriveRequest {
  case start
  case button(DriveOperation, revision: String?)
}

enum DriveReply: String {
  case starting = "Starting music"
  case resuming = "Resuming"
  case pausing = "Pausing"
  case playing = "Already playing"
  case next = "Next track"
  case previous = "Previous track"
  case busy = "Try again"
  case locked = "Phone locked"
  case login = "Sign-in needed"
  case changed = "Favorite changed"
  case other = "Other device"
  case ambiguous = "Multiple phones"
  case empty = "No track"
  case missing = "No player"
  case unavailable = "Unavailable"
  case limited = "Try later"
  case failed = "Couldn’t play"
  #if DEBUG && targetEnvironment(simulator)
    case preview = "Demo only"
  #endif

  var speech: String {
    switch self {
    case .starting: "Starting your driving favorite."
    case .resuming: "Resuming Spotify."
    case .playing: "Spotify is already playing."
    case .other: "Spotify is on another device. I left it playing there."
    case .ambiguous: "When parked, choose a car player in Aksara."
    case .missing: "I couldn’t find your player. Open Spotify when parked."
    case .login: "When parked, reconnect Spotify in Aksara."
    case .locked: "Your phone is locked. Check CarPlay access in Aksara when parked."
    case .limited, .busy: "Please try again in a moment."
    case .unavailable, .failed: "I couldn’t start Spotify."
    default: rawValue
    }
  }
}
