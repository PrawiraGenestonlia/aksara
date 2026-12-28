import Foundation

/// An exhibition has its own time base and original writing. No provider IDs,
/// playback metadata, network requests or imported timestamp syntax.
public struct ArtPiece: Sendable {
  public let title: String
  public let pair: Int?
  public let score: Score

  private init(_ title: String, _ pair: Int?, _ lines: [(Int, String)], length: Int) throws {
    self.title = title
    self.pair = pair
    let rows = lines.map { Row(start: Micros($0.0) * 1_000_000, text: $0.1) }
    score = try Score(rows: rows, duration: Micros(length) * 1_000_000, identity: title)
  }

  /// Accept a short literal inscription. Brackets and timestamps are printable text.
  public static func inscription(_ line: String) throws -> Self {
    let text = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !text.isEmpty, text.count <= 80, text.utf8.count <= 512 else { throw FormatError.limit }
    return try Self("Your words", nil, [(0, text)], length: 11)
  }

  public static let collection: [Self] = [
    (
      "First Light", 54,
      [
        (0, "We rose before the sun"), (5, "a field of small fires"),
        (10, "above the sleeping farms"), (16, "One by one"),
        (19, "the roofs let go"), (25, "and we became the morning"),
      ]
    ),
    (
      "Tide Table", 45,
      [
        (0, "The sea keeps time"), (5, "in long green ribbons"),
        (10, "A shoal turns"), (14, "a thousand silver commas"),
        (20, "The sea keeps time"), (25, "and never counts"),
      ]
    ),
    (
      "Last Stop", 7,
      [
        (0, "The last tram home"), (5, "Your cheek against the glass"),
        (11, "Every passing window"), (15, "gives you a different room"),
        (21, "All the way home"), (26, "the city reads to you"),
      ]
    ),
    (
      "After the Recital", 20,
      [
        (0, "The pianist has gone"), (6, "One note stays"),
        (10, "caught in the velvet"), (16, "We sit without speaking"),
        (22, "until the room"), (26, "gives it back"),
      ]
    ),
    (
      "In Bloom", 13,
      [
        (0, "A small wind"), (4, "unthreads the orchard"),
        (10, "Pink on the pavement"), (16, "pink in your hair"),
        (21, "The whole of April"), (26, "in a jacket pocket"),
      ]
    ),
    (
      "Darkroom", 39,
      [
        (0, "Keep the shutter open"), (5, "Stars write in circles"),
        (11, "around a quiet pin"), (16, "Keep the shutter open"),
        (22, "Let the dark"), (25, "develop slowly"),
      ]
    ),
    (
      "Heat Haze", 30,
      [
        (0, "Sand remembers the wind"), (6, "in lines so fine"),
        (11, "you could play them"), (16, "with a needle"),
        (21, "A record"), (25, "as wide as the desert"),
      ]
    ),
    (
      "Night Ferry", 1,
      [
        (0, "At the end of the pier"), (5, "the ferry folds the moon"),
        (11, "into the tide"), (16, "We leave a little light"),
        (22, "on either shore"), (27, "to find our way"),
      ]
    ),
  ].compactMap { try? Self($0.0, $0.1, $0.2, length: 34) }
}

/// Translate a monotonic clock into the current work without accumulating frame drift.
public struct ExhibitionClock: Sendable {
  private var start: Micros
  private var held: Micros?
  public private(set) var paused = false
  private var suspended = false
  public init(at now: Micros) { start = now }
  public func time(at now: Micros) -> Micros { max(0, (held ?? now) - start) }
  public mutating func toggle(at now: Micros) {
    paused.toggle()
    update(at: now)
  }
  // A sheet or app switch must respect an existing user pause and exclude time away.
  public mutating func suspend(_ value: Bool, at now: Micros) {
    suspended = value
    update(at: now)
  }
  private mutating func update(at now: Micros) {
    if paused || suspended {
      if held == nil { held = now }
    } else if let held {
      start += now - held
      self.held = nil
    }
  }
  public mutating func restart(at now: Micros) {
    start = now
    if held != nil { held = now }
  }
}
