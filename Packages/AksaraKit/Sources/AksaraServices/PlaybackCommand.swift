import AksaraKit
import Foundation

public enum PlaybackCommand: Equatable, Sendable {
  case play, pause, next, previous
  case seek(Micros)
  case shuffle(Bool)
  case repeatMode(RepeatMode)

  public enum RepeatMode: String, Sendable, Decodable {
    case off, context, track
    public var next: Self {
      switch self {
      case .off: .context
      case .context: .track
      case .track: .off
      }
    }
  }

  var restriction: String {
    switch self {
    case .play: "resuming"
    case .pause: "pausing"
    case .next: "skipping_next"
    case .previous: "skipping_prev"
    case .seek: "seeking"
    case .shuffle: "toggling_shuffle"
    case .repeatMode(.track): "toggling_repeat_track"
    case .repeatMode: "toggling_repeat_context"
    }
  }

  public func request(for track: PlayingTrack) -> URLRequest? {
    guard track.source == .spotify, track.allows(self) else { return nil }
    var url = URLComponents(string: "https://api.spotify.com/v1/me/player/")!
    var query: [URLQueryItem] = []
    var method = "PUT"
    switch self {
    case .play: url.path += "play"
    case .pause: url.path += "pause"
    case .next:
      url.path += "next"
      method = "POST"
    case .previous:
      url.path += "previous"
      method = "POST"
    case .seek(let time):
      url.path += "seek"
      let ms = min(track.song.duration / 1000 - 1, max(0, time / 1000))
      query.append(.init(name: "position_ms", value: String(ms)))
    case .shuffle(let enabled):
      url.path += "shuffle"
      query.append(.init(name: "state", value: String(enabled)))
    case .repeatMode(let mode):
      url.path += "repeat"
      query.append(.init(name: "state", value: mode.rawValue))
    }
    if let id = track.deviceID, !id.isEmpty { query.append(.init(name: "device_id", value: id)) }
    if !query.isEmpty { url.queryItems = query }
    guard let endpoint = url.url else { return nil }
    var request = URLRequest(url: endpoint, timeoutInterval: 8)
    request.httpMethod = method
    return request
  }
}
