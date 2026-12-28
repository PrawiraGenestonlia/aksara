import AksaraKit
import Foundation

public struct Endpoint: Decodable, Identifiable, Sendable, Hashable {
  public let id: String?
  public let name, type: String
  public let is_restricted: Bool
  public let is_private_session: Bool
  public enum Platform: String, Sendable {
    case phone, mac, tv
    public static var here: Self {
      #if os(tvOS)
        .tv
      #elseif os(macOS)
        .mac
      #else
        .phone
      #endif
    }
    public func matches(type: String, name: String) -> Bool {
      let kind = type.lowercased()
      switch self {
      case .phone: return kind == "smartphone"
      case .mac: return kind == "computer"
      case .tv:
        return ["tv", "stb"].contains(kind) || name.localizedCaseInsensitiveContains("Apple TV")
      }
    }
  }
  public var controllable: Bool {
    guard let id, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    return !is_restricted && !is_private_session
  }
  public static func select(_ devices: [Endpoint], platform: Platform, pinned: String) -> Endpoint?
  {
    let options = devices.filter {
      guard $0.controllable, let id = $0.id else { return false }
      return pinned.isEmpty ? platform.matches(type: $0.type, name: $0.name) : id == pinned
    }
    return options.count == 1 ? options.first : nil
  }
}

public enum Shelf: String, CaseIterable, Hashable, Sendable, Codable {
  case playlists = "Playlists"
  case albums = "Albums"
  case songs = "Songs"
  var path: String {
    switch self {
    case .playlists: "playlists"
    case .albums: "albums"
    case .songs: "tracks"
    }
  }
  var kind: String {
    switch self {
    case .playlists: "playlist"
    case .albums: "album"
    case .songs: "track"
    }
  }
}

public enum MusicSource: String, Sendable {
  case spotify = "Spotify"
  case appleMusic = "Apple Music"
}

public struct Release: Identifiable, Sendable, Hashable, Codable {
  public let id: String
  public let name, detail: String
  public let cover: URL?
  public var durationMS: Int? = nil
  public let shelf: Shelf
  /// Spotify IDs are alphanumeric. Namespace native IDs, including offline
  /// library IDs, so pins, selections and artwork never cross services.
  public var source: MusicSource { id.hasPrefix("apple:") ? .appleMusic : .spotify }
  public var uri: String {
    source == .appleMusic ? "\(id):\(shelf.kind)" : "spotify:\(shelf.kind):\(id)"
  }
  public private(set) var playlistEntryID: String?

  public func play(device: String, parent: Release? = nil) throws -> URLRequest {
    guard source == .spotify, parent?.source != .appleMusic, !device.isEmpty else {
      throw FormatError.invalid
    }
    var url = URLComponents(string: "https://api.spotify.com/v1/me/player/play")!
    url.queryItems = [.init(name: "device_id", value: device)]
    var request = URLRequest(url: url.url!, timeoutInterval: 10)
    request.httpMethod = "PUT"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var body: [String: Any]
    if let parent {
      body = ["context_uri": parent.uri, "offset": ["uri": uri]]
    } else if shelf == .songs {
      body = ["uris": [uri]]
    } else {
      body = ["context_uri": uri]
    }
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
  }
}

extension Release {
  public init(
    appleMusicID: String, name: String, detail: String, cover: URL?, shelf: Shelf,
    duration: TimeInterval? = nil, playlistEntryID: String? = nil
  ) {
    self.init(id: "apple:" + appleMusicID, name: name, detail: detail, cover: cover, shelf: shelf)
    self.playlistEntryID = playlistEntryID
    if let duration, duration.isFinite, (0...86_400).contains(duration) {
      durationMS = Int((duration * 1000).rounded())
    }
  }

  public init(_ track: PlayingTrack) {
    self.init(
      id: track.song.id, name: track.song.title, detail: track.artists, cover: track.cover,
      durationMS: Int(track.song.duration / 1000), shelf: .songs)
  }
}

public struct LibraryPage: Sendable {
  public let entries: [Release]
  public let next: Int?
  public init(entries: [Release], next: Int?) {
    self.entries = entries
    self.next = next
  }
  public static func request(_ shelf: Shelf, parent: Release? = nil, offset: Int) -> URLRequest {
    let path =
      if let parent {
        parent.shelf == .albums ? "albums/\(parent.id)/tracks" : "playlists/\(parent.id)/items"
      } else { "me/" + shelf.path }
    return URLRequest(
      url: URL(string: "https://api.spotify.com/v1/\(path)?limit=30&offset=\(max(0,offset))")!,
      timeoutInterval: 12)
  }

  public init(data: Data, shelf: Shelf, parent: Release? = nil) throws {
    struct Named: Decodable { let name: String? }
    struct Owner: Decodable { let display_name: String? }
    struct Picture: Decodable { let url: String }
    struct Album: Decodable { let images: [Picture]? }
    struct Item: Decodable {
      let name, id, type: String?
      let duration_ms: Int?
      let images: [Picture]?
      let owner: Owner?
      let artists: [Named]?
      let album: Album?
    }
    struct Row: Decodable {
      let item: Item?
      enum Keys: String, CodingKey { case album, track, item, id }
      init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: Keys.self) else {
          item = nil
          return
        }
        if c.contains(.id) {
          item = try? Item(from: decoder)
        } else {
          item = [.item, .track, .album].compactMap { try? c.decode(Item.self, forKey: $0) }.first
        }
      }
    }
    struct Page: Decodable {
      let offset: Int
      let next: String?
      let items: [Row]
    }
    guard data.count <= 10_485_760 else { throw FormatError.limit }
    let page = try JSONDecoder().decode(Page.self, from: data)
    guard (0...100000).contains(page.offset), page.items.count <= 50 else {
      throw FormatError.limit
    }
    next = page.next == nil || page.items.isEmpty ? nil : page.offset + page.items.count
    entries = page.items.compactMap { row in
      guard let value = row.item, let id = value.id, !id.isEmpty, id.count <= 64,
        id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
        let title = value.name, value.type == nil || value.type == shelf.kind
      else { return nil }
      let pictures = value.images ?? value.album?.images ?? []
      let cover = pictures.compactMap { URL(string: $0.url) }.first {
        guard let host = $0.host else { return false }
        return $0.scheme == "https"
          && (host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com")
            || host.hasSuffix(".spotify.com"))
      }
      let detail =
        value.owner?.display_name ?? value.artists?.compactMap(\.name).joined(separator: ", ")
        ?? parent?.name ?? "Spotify"
      return Release(
        id: id, name: title, detail: detail, cover: cover ?? parent?.cover,
        durationMS: value.duration_ms, shelf: shelf)
    }
  }
}
