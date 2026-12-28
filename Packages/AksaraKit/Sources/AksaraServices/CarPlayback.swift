import AksaraKit
import Foundation

/// A dashboard action always asks Spotify for current state before choosing a
/// request. Never reuse the last observed state from the phone's foreground UI.
public enum CarPlayback {
  public enum Action: Sendable {
    case previous, toggle, next, preset(Release), resume

    /// Starting a drive without a preset should never pause a playing song.
    public static func start(favorite: Release?) -> Self {
      favorite.map(Self.preset) ?? .resume
    }
  }

  public enum Failure: Error, Equatable {
    case alreadyPlaying, unavailable, restricted, otherOutput, noPlayer, multiplePlayers,
      nothingPlaying
  }

  public static func request(
    _ action: Action, current: PlayingTrack?, devices: [Endpoint], selected: String
  ) throws -> URLRequest {
    if let current {
      let matches =
        selected.isEmpty
        ? Endpoint.Platform.phone.matches(type: current.deviceType, name: current.device)
        : current.deviceID == selected
      guard matches else { throw Failure.otherOutput }
      guard let id = current.deviceID else { throw Failure.restricted }
      let command: PlaybackCommand
      switch action {
      case .previous: command = .previous
      case .toggle: command = current.playing ? .pause : .play
      case .resume:
        guard !current.playing else { throw Failure.alreadyPlaying }
        command = .play
      case .next: command = .next
      case .preset(let record):
        guard current.canStartItem else { throw Failure.restricted }
        return try record.play(device: id)
      }
      guard let request = command.request(for: current) else { throw Failure.restricted }
      return request
    }
    switch action {
    case .previous, .next: throw Failure.nothingPlaying
    default: break
    }
    guard let id = Endpoint.select(devices, platform: .phone, pinned: selected)?.id else {
      if selected.isEmpty
        && devices.filter({
          $0.controllable && Endpoint.Platform.phone.matches(type: $0.type, name: $0.name)
        }).count > 1
      {
        throw Failure.multiplePlayers
      }
      throw Failure.noPlayer
    }
    if case .preset(let record) = action { return try record.play(device: id) }
    var components = URLComponents(string: "https://api.spotify.com/v1/me/player/play")!
    components.queryItems = [.init(name: "device_id", value: id)]
    guard let url = components.url else { throw Failure.unavailable }
    var request = URLRequest(url: url, timeoutInterval: 8)
    request.httpMethod = "PUT"
    return request
  }
}
