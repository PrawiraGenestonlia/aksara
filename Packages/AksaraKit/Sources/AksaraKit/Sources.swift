import Foundation

public struct Permission: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let display = Permission(rawValue: 1), relay = Permission(rawValue: 2),
    lookup = Permission(rawValue: 4)
  public func allowed(lyrics: Self, consent: Self, fresh: Bool, trusted: Bool) -> Self {
    guard fresh else { return [] }
    var result = intersection(lyrics).intersection(consent)
    if !trusted || !result.contains(.display) { result.remove(.relay) }
    return result
  }
}

public struct Recording: Codable, Sendable, Hashable {
  public static let durationTolerance: Micros = 1_800_000
  public var id, title, artist, edition, album, isrc: String
  public var duration: Micros
  public init(
    id: String = "", title: String, artist: String, edition: String = "", album: String = "",
    isrc: String = "", duration: Micros
  ) {
    self.id = id
    self.title = title
    self.artist = artist
    self.edition = edition
    self.album = album
    self.isrc = isrc
    self.duration = duration
  }
  public static func key(_ text: String) -> String {
    text.precomposedStringWithCanonicalMapping.lowercased().split(whereSeparator: \.isWhitespace)
      .joined(separator: " ")
  }
  public func rank(_ candidate: Recording) -> Int? {
    guard (1...86_400_000_000).contains(duration),
      (1...86_400_000_000).contains(candidate.duration),
      abs(duration - candidate.duration) <= Self.durationTolerance,
      Self.key(edition) == Self.key(candidate.edition)
    else { return nil }
    for (a, b) in [
      (isrc, candidate.isrc), (artist, candidate.artist), (album, candidate.album),
      (title, candidate.title),
    ] {
      if !a.isEmpty && !b.isEmpty && Self.key(a) != Self.key(b) { return nil }
    }
    if !id.isEmpty && id == candidate.id { return 3 }
    if !isrc.isEmpty && Self.key(isrc) == Self.key(candidate.isrc) { return 2 }
    return [title, artist, candidate.title, candidate.artist].allSatisfy { !Self.key($0).isEmpty }
      ? 1 : nil
  }
  public func resolve(_ choices: [Recording], consent: Bool) -> Int? {
    guard consent else { return nil }
    let ranked = choices.indices.compactMap { i in rank(choices[i]).map { (i, $0) } }
    let best = ranked.filter { $0.1 == ranked.map(\.1).max() }
    return best.count == 1 ? best.first?.0 : nil
  }
}

public enum ProviderReply: Sendable, Equatable {
  case found(String)
  case missing, offline
  case limited(Int)
  case server, malformed, instrumental, mismatch, denied
}
public struct OfflineProvider: Sendable {
  public init() {}
  public func request(
    consent: Bool, replies: [ProviderReply], wait: @Sendable (Duration) async throws -> Void
  ) async throws -> ProviderReply {
    guard consent else { return .denied }
    for (i, r) in replies.prefix(3).enumerated() {
      try Task.checkCancellation()
      guard i < 2 && i + 1 < replies.count else { return r }
      switch r {
      case .limited(let delay): try await wait(.seconds(max(1, delay)))
      case .server, .offline: try await wait(.seconds(1 << i))
      default: return r
      }
    }
    return .missing
  }
}

public final class BlueStatus: NSObject, XMLParserDelegate {
  public private(set) var fields = [String: String]()
  private var stack = [String]()
  private var failed = false
  public static func parse(_ xml: String) throws -> BlueStatus {
    guard xml.utf8.count <= 65536, !xml.contains("<!"), !xml.contains("\0") else {
      throw FormatError.invalid
    }
    let status = BlueStatus()
    let parser = XMLParser(data: Data(xml.utf8))
    parser.shouldResolveExternalEntities = false
    parser.delegate = status
    guard parser.parse(), !status.failed, status.stack.isEmpty else { throw FormatError.invalid }
    return status
  }
  public func parser(
    _ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
    attributes a: [String: String]
  ) {
    guard stack.count < 12, !stack.isEmpty || name == "status" else {
      failed = true
      p.abortParsing()
      return
    }
    if stack.isEmpty { fields["etag"] = a["etag"] }
    stack.append(name)
  }
  public func parser(_ p: XMLParser, foundCharacters text: String) {
    if stack.count == 2, let k = stack.last,
      [
        "state", "service", "artist", "name", "album", "title1", "title2", "title3", "secs",
        "totlen", "syncStat",
      ].contains(k)
    {
      fields[k, default: ""] += text
    }
  }
  public func parser(
    _ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) { _ = stack.popLast() }
  public func transport(approved: Set<String>, hasScore: Bool) -> String {
    if fields["state"] == "stop" { return "clear" }
    guard let service = fields["service"], approved.contains(service) else { return "denied" }
    guard hasScore, let s = Int(fields["secs"] ?? ""), let d = Int(fields["totlen"] ?? ""), d > 0,
      s >= 0, s < d
    else { return "ambient" }
    switch fields["state"] {
    case "play", "stream": return "playing"
    case "pause": return "paused"
    default: return "ambient"
    }
  }
}
