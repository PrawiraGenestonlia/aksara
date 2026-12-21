import CryptoKit
import Foundation

public typealias Micros = Int64
public enum FormatError: Error { case limit, invalid, unsupported }
public enum Family: String, Sendable, Codable {
  case tide = "Tide"
  case folds = "Folds"
  case halo = "Halo"
}

public struct Span: Sendable, Equatable {
  public let text: String
  public let start, end: Micros
  public let explicitEnd: Bool
}

public struct Cue: Sendable, Equatable {
  public let start, end: Micros
  public let text, lane, language: String
  public let phrasing: Phrasing
  public let inferred: Bool
  public let spans: [Span]
  public let motif: String
  public let occurrence: Int
  public let poster: Bool
  public var vertical: Bool {
    (2...6).contains(text.count)
      && text.unicodeScalars.allSatisfy { (0x3400...0x9fff).contains($0.value) }
  }
}

struct Row {
  var start: Micros
  var end: Micros?
  var text: String
  var lane = "", language = ""
  var words: [Word] = []
  struct Word {
    var start: Micros
    var end: Micros?
    var text: String
  }

  func validated(until limit: Micros) -> [Span] {
    guard !words.isEmpty, words.map(\.text).joined() == text else { return [] }
    var spans = [Span]()
    var count = 0
    for (i, w) in words.enumerated() {
      let next = i + 1 < words.count ? words[i + 1].start : limit
      let end = w.end ?? next
      count += w.text.count
      guard w.start >= start, w.start < end, end <= next, next <= limit,
        !w.text.isEmpty, count <= text.count
      else { return [] }
      spans.append(Span(text: w.text, start: w.start, end: end, explicitEnd: w.end != nil))
    }
    return count == text.count ? spans : []
  }
}

public struct Score: Sendable {
  /// An empty performance still has a song clock and an environment.
  public static let instrumental = try? Score(
    rows: [], duration: 86_400_000_000, identity: "instrumental")
  public let duration: Micros
  public let family: Family
  public let cues: [Cue]
  public let seed: UInt8
  public let reading: SongReading
  public let journey: Journey
  public let pulse: VocalPulse
  public let passages: PassageScore
  private let maxEnds: [Micros]

  init(rows: [Row], duration: Micros, identity: String) throws {
    guard (1...86_400_000_000).contains(duration), rows.count <= 5000 else {
      throw FormatError.limit
    }
    let sorted = rows.sorted { $0.start < $1.start }
    var counts = [String: Int]()
    let keys = sorted.map {
      $0.text.precomposedStringWithCanonicalMapping.lowercased().filter {
        !$0.isPunctuation && !$0.isWhitespace
      }
    }
    for (i, key) in keys.enumerated() where sorted[i].start < duration && !key.isEmpty {
      counts[key, default: 0] += 1
    }
    var seen = [String: Int]()
    var cues = [Cue]()
    var maxima = [Micros]()
    var next = [String: Micros]()
    var ends = [Micros](repeating: duration, count: sorted.count)
    for i in sorted.indices.reversed() {
      let r = sorted[i]
      guard abs(r.start) <= 172_800_000_000, r.text.count <= 512,
        r.text.utf8.count <= 4096, r.words.count <= 512
      else { throw FormatError.limit }
      if let end = r.end, end <= r.start { throw FormatError.invalid }
      let boundary = next[r.lane] ?? duration
      ends[i] = min(duration, r.end ?? min(r.start + 8_000_000, boundary))
      next[r.lane] = r.start
    }
    for (i, r) in sorted.enumerated() {
      let key = keys[i]
      let end = ends[i]
      guard !r.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, end > max(0, r.start)
      else { continue }
      seen[key, default: 0] += 1
      let hook =
        counts[key, default: 0] > 1 && (4...20).contains(key.count)
        && r.text.allSatisfy { $0.isASCII }
      cues.append(
        Cue(
          start: max(0, r.start), end: end, text: r.text, lane: r.lane, language: r.language,
          phrasing: Phrasing(r.text),
          inferred: r.end == nil, spans: r.validated(until: end), motif: key,
          occurrence: seen[key, default: 1], poster: hook))
      maxima.append(max(maxima.last ?? 0, end))
    }
    let lengths = cues.map { $0.end - $0.start }.sorted()
    let median = lengths.isEmpty ? 0 : lengths[lengths.count / 2]
    let repeated = seen.values.contains { $0 > 1 }
    if cues.count >= 4 && median <= 2_650_000 && (repeated || median <= 2_150_000) {
      family = .folds
    } else if cues.count >= 4 && median >= 3_150_000 && !repeated {
      family = .halo
    } else {
      family = .tide
    }
    self.cues = cues
    pulse = VocalPulse(cues)
    reading = SongReading(cues)
    journey = Journey(cues: cues, reading: reading, duration: duration)
    self.duration = duration
    maxEnds = maxima
    seed =
      Data(
        SHA256.hash(data: Data(("Aksara-v1|" + identity + "|" + keys.joined(separator: "\n")).utf8))
      ).first ?? 0
    passages = PassageScore(cues: cues, journey: journey, seed: Int(seed))
  }

  // Upper bound shared with lyric lookup, including overlapping vocal lanes.
  private func nextCue(after t: Micros) -> Int {
    var lo = 0
    var hi = cues.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if cues[mid].start <= t { lo = mid + 1 } else { hi = mid }
    }
    return lo
  }

  /// Only introduce the record once. Leave the stage illuminated through
  /// instrumental breaks and let the last image run out.
  public func leadIn(at t: Micros, still: Bool = false) -> Double {
    guard let start = cues.first?.start, t < start else { return 0 }
    return min(interlude(at: t, still: still), Self.opening(at: t, still: still))
  }

  /// Put the record away after the identification beat even if an intro lasts
  /// a minute. The listener sees the chosen location before the voice enters.
  public static func opening(at t: Micros, still: Bool = false) -> Double {
    if still { return t < 4_600_000 ? 1 : 0 }
    let x = max(0, min(1, (5_400_000 - Double(t)) / 1_050_000))
    return x * x * (3 - 2 * x)
  }

  /// Smooth envelope for a vocal rest. Sampling the playback position also handles pause and seek.
  public func interlude(at t: Micros, still: Bool = false) -> Double {
    let i = nextCue(after: t)
    let beginning: Micros = i == 0 ? 0 : maxEnds[i - 1]
    let end = i == cues.count ? duration : cues[i].start
    guard end > t, i == 0 || beginning <= t, end - beginning >= (i == 0 ? 1_200_000 : 6_000_000)
    else { return 0 }
    if still { return 1 }
    let rise = i == 0 ? 1.0 : Double(t - beginning) / 850_000
    let fall = i == cues.count ? 1.0 : Double(end - t) / 780_000
    let x = min(1, max(0, min(rise, fall)))
    return x * x * (3 - 2 * x)
  }

  public func indices(at t: Micros) -> [Int] {
    var lo = nextCue(after: t)
    var result = [Int]()
    while lo > 0 && maxEnds[lo - 1] > t {
      lo -= 1
      if cues[lo].end > t { result.append(lo) }
    }
    return result.reversed()
  }
}
