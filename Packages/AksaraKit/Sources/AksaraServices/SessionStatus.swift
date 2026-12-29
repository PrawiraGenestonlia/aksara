import AksaraKit
import CryptoKit
import Foundation

/// Status is available independently of the optional now-playing display.
public enum SessionStatus: Equatable, Sendable {
  case idle, privateSession, unavailable
  case playing(phone: Bool)
  case paused(phone: Bool)
  case reauthorize, forbidden
  case limited(Int)

  public static func response(code: Int, body: Data, retryAfter: String? = nil) -> Self {
    struct Playback: Decodable {
      struct Device: Decodable {
        let is_active, is_private_session: Bool
        let type: String
      }
      let device: Device?
      let is_playing: Bool
    }
    switch code {
    case 204: return .idle
    case 401: return .reauthorize
    case 403: return .forbidden
    case 429: return .limited(max(1, Int(retryAfter ?? "") ?? 60))
    case 200:
      guard body.count <= 1_048_576,
        let value = try? JSONDecoder().decode(Playback.self, from: body)
      else { return .unavailable }
      guard let device = value.device else { return .idle }
      if device.is_private_session { return .privateSession }
      guard device.is_active else { return .idle }
      let phone = device.type.lowercased() == "smartphone"
      return value.is_playing ? .playing(phone: phone) : .paused(phone: phone)
    default: return .unavailable
    }
  }
}

public struct SessionLogin: Sendable {
  public static let scheme = "local-aksara-phone-spotify"
  public static let redirect = scheme + "://callback"
  public static let scope = "user-read-playback-state"
  public static let controlScope = "user-modify-playback-state"
  public static let requiredScopes = [
    scope, controlScope, "playlist-read-private", "playlist-read-collaborative",
    "user-library-read",
  ]
  public static func hasAccess(_ scope: String) -> Bool {
    Set(requiredScopes).isSubset(of: Set(scope.split(separator: " ").map(String.init)))
  }
  public let verifier: String
  public let state: String
  public let client: String

  private static func encoded(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  public init?(client: String) {
    let clean = client.trimmingCharacters(in: .whitespacesAndNewlines)
    guard clean.utf8.count == 32, clean.allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
      return nil
    }
    self.client = clean
    verifier = SymmetricKey(size: .bits256).withUnsafeBytes { Self.encoded(Data($0)) }
    state = SymmetricKey(size: .bits256).withUnsafeBytes { Self.encoded(Data($0)) }
  }
  public var url: URL? {
    var c = URLComponents()
    c.scheme = "https"
    c.host = "accounts.spotify.com"
    c.path = "/authorize"
    let challenge = Self.encoded(Data(SHA256.hash(data: Data(verifier.utf8))))
    let items: [URLQueryItem] = [
      .init(name: "client_id", value: client), .init(name: "response_type", value: "code"),
      .init(name: "redirect_uri", value: Self.redirect),
      .init(name: "scope", value: Self.requiredScopes.joined(separator: " ")),
      .init(name: "state", value: state), .init(name: "code_challenge_method", value: "S256"),
      .init(name: "code_challenge", value: challenge),
    ]
    // Encode the callback as one query parameter, including its scheme separator.
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    c.percentEncodedQuery = items.map { item in
      item.name + "="
        + ((item.value ?? "").addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined(separator: "&")
    return c.url
  }
  public enum Failure: Error, Equatable, Sendable {
    case destination, state, malformed, declined, scope, clientID, unavailable, provider
    public static func providerError(_ error: String) -> Self {
      switch error {
      case "access_denied": .declined
      case "invalid_scope": .scope
      case "invalid_client", "unauthorized_client": .clientID
      case "temporarily_unavailable", "server_error": .unavailable
      default: .provider
      }
    }
  }

  public func result(from url: URL) -> Result<String, Failure> {
    // A browser can normalize the empty authority path or leave an empty fragment.
    // Never accept response parameters in the fragment or an alternative callback host.
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.scheme?.lowercased() == Self.scheme,
      components.percentEncodedHost?.lowercased() == "callback",
      ["", "/"].contains(components.percentEncodedPath),
      ["", "_=_"].contains(components.percentEncodedFragment ?? ""),
      components.port == nil, components.user == nil, components.password == nil
    else { return .failure(.destination) }
    let query = components.queryItems ?? []
    guard query.filter({ $0.name == "state" }).map(\.value) == [state]
    else { return .failure(.state) }
    let errors = query.filter { $0.name == "error" }
    let codes = query.filter { $0.name == "code" }
    if !errors.isEmpty {
      guard errors.count == 1, codes.isEmpty, let error = errors[0].value else {
        return .failure(.malformed)
      }
      return .failure(.providerError(error))
    }
    guard codes.count == 1, let code = codes[0].value, !code.isEmpty
    else { return .failure(.malformed) }
    return .success(code)
  }
  public func code(from url: URL) -> String? { try? result(from: url).get() }
}

/// The web sheet and the app URL handler may report the same return in either order.
public struct LoginAttempt: Sendable {
  public let login: SessionLogin
  public private(set) var consumed = false
  public init(_ login: SessionLogin) { self.login = login }
  public mutating func consume(_ url: URL) -> Result<String, SessionLogin.Failure>? {
    guard !consumed else { return nil }
    let result = login.result(from: url)
    // A foreign or obsolete deep link must not cancel a newer pending request.
    if result != .failure(.state) && result != .failure(.destination) { consumed = true }
    return result
  }
}

/// A read-only track snapshot. Midpoint sampling avoids treating Spotify's state-change
/// timestamp as the current time. A new snapshot replaces this one after a pause or seek.
public struct PlayingTrack: Sendable {
  public let song: Recording
  public let source: MusicSource
  public let playing: Bool
  public let cover: URL?
  public let artists: String
  public let device: String
  public let deviceID: String?
  public let deviceType: String
  public let shuffle: Bool
  public let repeatMode: PlaybackCommand.RepeatMode
  private let restricted: Bool
  private let disallows: [String: Bool]
  public var outputLabel: String { (playing ? "Playing on " : "Paused on ") + device }
  public var canStartItem: Bool {
    deviceID != nil && !restricted && disallows["interrupting_playback"] != true
  }
  public func allows(_ command: PlaybackCommand) -> Bool {
    (source == .appleMusic || deviceID != nil) && !restricted
      && disallows[command.restriction] != true
  }
  // Only for ordering state changes, never for extrapolating playback position.
  let changedAt: Int64?
  private let sampled, progress, correction: Micros

  #if os(macOS)
    init?(desktopSong song: Recording, playing: Bool, seconds: Double, sampled: Micros,
      previous: PlayingTrack?) {
      guard seconds.isFinite, seconds >= 0, seconds <= Double(song.duration) / 1e6 else { return nil }
      self.song = song
      source = .spotify
      self.playing = playing
      artists = song.artist
      cover = nil
      device = "Spotify for Mac"
      deviceType = "Computer"
      deviceID = nil
      shuffle = false
      repeatMode = .off
      restricted = true
      disallows = [:]
      self.sampled = sampled
      changedAt = sampled
      progress = Micros((seconds * 1e6).rounded())
      if let previous, playing, previous.playing, previous.song == song,
        let expected = previous.position(at: sampled), abs(expected - progress) < 350_000
      {
        correction = expected - progress
      } else { correction = 0 }
    }
  #endif

  /// Native MusicKit playback has a local clock and no Connect device.
  public init?(
    appleMusic item: Release, album: String, playing: Bool, seconds: TimeInterval,
    sampled: Micros, shuffle: Bool, repeatMode: PlaybackCommand.RepeatMode
  ) {
    guard item.source == .appleMusic, item.shelf == .songs, !item.name.isEmpty,
      let length = item.durationMS, length > 0, length <= 86_400_000, seconds.isFinite
    else { return nil }
    source = .appleMusic
    song = Recording(
      id: item.id, title: item.name, artist: item.detail, album: album,
      duration: Micros(length) * 1000)
    artists = item.detail
    cover = item.cover
    device = "Apple Music"
    deviceType = "music"
    deviceID = nil
    self.playing = playing
    self.shuffle = shuffle
    self.repeatMode = repeatMode
    restricted = false
    disallows = [:]
    self.sampled = sampled
    changedAt = sampled
    progress = Micros(max(0, min(Double(song.duration), seconds * 1_000_000)))
    correction = 0
  }

  public init?(body: Data, sent: Micros, received: Micros, previous: PlayingTrack? = nil) {
    source = .spotify
    struct State: Decodable {
      struct Track: Decodable {
        struct Named: Decodable { let name: String }
        let name, type: String
        let id: String?
        let artists: [Named]
        struct Album: Decodable {
          struct Cover: Decodable { let url: String }
          let name: String
          let images: [Cover]?
        }
        let album: Album?
        let duration_ms: Int64
        let is_local: Bool?
      }
      struct Device: Decodable {
        let id, name: String?
        let type: String
        let is_restricted: Bool?
      }
      struct Actions: Decodable { let disallows: [String: Bool]? }
      let device: Device
      let actions: Actions?
      let shuffle_state: Bool?
      let repeat_state: String?
      let currently_playing_type: String?
      let timestamp: Int64?
      let progress_ms: Int64
      let item: Track
    }
    switch SessionStatus.response(code: 200, body: body) {
    case .playing: playing = true
    case .paused: playing = false
    default: return nil
    }
    guard sent >= 0, received >= sent, received - sent <= 3_000_000,
      let state = try? JSONDecoder().decode(State.self, from: body),
      (state.currently_playing_type ?? "track") == "track", state.item.type == "track",
      state.item.is_local != true,
      let artist = state.item.artists.first?.name, !Recording.key(artist).isEmpty,
      !Recording.key(state.item.name).isEmpty, (1_000...3_600_000).contains(state.item.duration_ms),
      (0...state.item.duration_ms).contains(state.progress_ms)
    else { return nil }
    artists = state.item.artists.map(\.name).joined(separator: ", ")
    cover = state.item.album?.images?.compactMap { URL(string: $0.url) }.first {
      $0.scheme == "https" && $0.host == "i.scdn.co" && $0.user == nil && $0.password == nil
    }
    let identifier = state.device.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    deviceID = identifier.isEmpty ? nil : identifier
    deviceType = state.device.type
    let name = state.device.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !name.isEmpty {
      device = name
    } else {
      device =
        switch state.device.type.lowercased() {
        case "computer": "a computer"
        case "smartphone": "a phone"
        case "speaker": "a speaker"
        case "tv", "stb": "a TV"
        case "tablet": "a tablet"
        default: "a Spotify device"
        }
    }
    shuffle = state.shuffle_state ?? false
    repeatMode = PlaybackCommand.RepeatMode(rawValue: state.repeat_state ?? "") ?? .off
    restricted = state.device.is_restricted == true
    disallows = state.actions?.disallows ?? [:]
    sampled = sent + (received - sent) / 2
    changedAt = state.timestamp
    progress = state.progress_ms * 1000
    song = Recording(
      id: state.item.id ?? "", title: state.item.name, artist: artist,
      album: state.item.album?.name ?? "", duration: state.item.duration_ms * 1000)
    // Blend small sampling differences over the next beat. Seeks, pauses, changes
    // of song or output, and stale clocks take the reported position immediately.
    if let previous, playing, previous.playing, previous.song == song,
      previous.deviceID == deviceID, previous.device == device,
      let expected = previous.position(at: sampled), abs(expected - progress) < 350_000
    {
      correction = expected - progress
    } else {
      correction = 0
    }
  }
  public func position(at host: Micros) -> Micros? {
    guard host >= sampled, host - sampled < 7_000_000 else { return nil }
    let age = host - sampled
    let residual = max(0, 1 - Double(age) / 1_400_000)
    return min(
      song.duration,
      progress + (playing ? age : 0) + Micros(Double(correction) * residual * residual))
  }
}
