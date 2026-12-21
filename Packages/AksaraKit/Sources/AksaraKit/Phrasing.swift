import Foundation

/// Break long lines once when importing. Only replace an existing ordinary space.
/// Leave scripts without spaces, explicit line breaks and exact word timing to the system shaper.
public struct Phrasing: Sendable, Equatable {
  public let wide, narrow: String
  public struct Pair: Equatable, Sendable {
    public let first, second: String
    public let emphasisFirst: Bool
  }
  public let pair: Pair?
  public let shape: Int
  public let individualLetters: Bool
  public let han: Bool
  /// The written pause between Han phrases, in original Character offsets.
  public let hanPause: Range<Int>?

  // Plan the two voices once, without splitting a word, a grapheme or a joined script.
  private static func pair(_ line: String, shape: Int, balanced: String) -> Pair? {
    guard (7...42).contains(line.count),
      !line.contains("\n"), !line.contains("  ")
    else { return nil }
    let words = line.split(separator: " ")
    guard let first = words.first, let last = words.last, words.count >= 2,
      words.joined(separator: " ") == line
    else { return nil }
    let strongStart = SongReading.titleMood(String(first)) != nil
    let strongEnd = SongReading.titleMood(String(last)) != nil
    let leadIn = [
      "where", "when", "what", "your", "that", "this", "then", "with", "from", "until", "there",
    ]
    if first.count >= 4 && line.count <= 22 && !leadIn.contains(first.lowercased())
      && (strongStart || (!strongEnd && (shape % 3 == 1 || last.count < 4)))
    {
      return Pair(
        first: String(first), second: words.dropFirst().joined(separator: " "), emphasisFirst: true)
    }
    if last.count >= 4 && line.count <= 24 && (strongEnd || shape % 3 != 2 || last.count >= 6) {
      return Pair(
        first: words.dropLast().joined(separator: " "), second: String(last), emphasisFirst: false)
    }
    let chunks = balanced.split(separator: "\n")
    guard chunks.count == 2 else { return nil }
    return Pair(
      first: String(chunks[0]), second: String(chunks[1]),
      emphasisFirst: !leadIn.contains(first.lowercased()) && shape % 2 == 1)
  }

  init(_ line: String) {
    shape = line.utf8.reduce(0) { ($0 * 31 + Int($1)) % 997 }
    // Keep joined scripts, emoji, combining marks and right-to-left runs intact.
    individualLetters = line.unicodeScalars.allSatisfy {
      $0.isASCII || (0x00C0...0x024F).contains($0.value) || (0x2010...0x2026).contains($0.value)
    }
    let count = line.count
    if (2...24).contains(count),
      line.unicodeScalars.allSatisfy({
        (0x3400...0x9fff).contains($0.value) || $0 == " " || $0 == "　" || $0 == "\n"
      })
    {
      let parts = line.split(whereSeparator: \.isWhitespace)
      if parts.count == 2, parts.allSatisfy({ (1...12).contains($0.count) }),
        parts[0].startIndex == line.startIndex, parts[1].endIndex == line.endIndex
      {
        hanPause = parts[0].count..<(count - parts[1].count)
        han = true
      } else {
        hanPause = nil
        han = parts.count == 1 && parts[0].count == count && count <= 18
      }
    } else {
      han = false
      hanPause = nil
    }
    guard (13...62).contains(count), !line.contains("\n") else {
      pair = individualLetters ? Self.pair(line, shape: shape, balanced: line) : nil
      wide = line
      narrow = line
      return
    }
    let words = line.split(separator: " ", omittingEmptySubsequences: false)
    var best: String.Index?
    var minCost = Double.infinity
    let joins: Set<String> = [
      "a", "an", "the", "with", "from", "of", "on", "to", "my", "our", "your", "and", "or", "but",
      "in",
    ]
    if words.count > 2 {
      for i in 1..<words.count {
        let boundary = words[i - 1].endIndex
        let left = line.distance(from: line.startIndex, to: boundary)
        let right = count - left - 1
        guard min(left, right) >= count / 4, !words[i].isEmpty, !words[i - 1].isEmpty else {
          continue
        }
        let previous = words[i - 1].lowercased()
        var cost = Double(abs(left - right))
        if joins.contains(previous) { cost += 10 }
        if let last = previous.last, ",.!?…—".contains(last) { cost -= 9 }
        if ["and", "but", "when", "or", "where"].contains(words[i].lowercased()) { cost -= 5 }
        if cost < minCost {
          minCost = cost
          best = boundary
        }
      }
    }
    var balanced = line
    if let best { balanced.replaceSubrange(best...best, with: "\n") }
    pair = individualLetters ? Self.pair(line, shape: shape, balanced: balanced) : nil
    wide = count < 30 ? line : balanced
    narrow = balanced
  }
}

/// Seconds are measured from the cue's actual start. A seek reproduces the same frame.
public struct LyricMotion: Sendable {
  public let elapsed, remaining, fraction, entrance, exit, stagger: Double
  public let release: Double
  public static let trail: Micros = 720_000

  // A line dissolves across the next downbeat. Rapid cues release inside their own window.
  public func arrival(at location: Double) -> Double {
    let t = min(1, max(0, (elapsed - location * stagger) / entrance))
    return 1 - pow(1 - t, 3)
  }
  public init(cue: Cue, at time: Micros) {
    let duration = max(0.000001, Double(cue.end - cue.start) / 1e6)
    elapsed = min(duration, max(0, Double(time - cue.start) / 1e6))
    remaining = max(0, duration - elapsed)
    fraction = elapsed / duration
    let dense = duration < 2.35 || cue.text.count > 55
    entrance = min(dense ? 0.105 : 0.46, duration * (dense ? 0.10 : 0.136))
    exit = min(dense ? 0.08 : 0.23, duration * 0.065)
    stagger = dense ? 0 : min(0.38, duration * 0.09)
    let tail = dense ? 0 : min(0.26, duration * 0.055)
    release = min(1, max(0, (Double(time - cue.end) / 1e6 + exit) / (exit + tail)))
  }
  public func reveal(at location: Double) -> Double {
    let end = min(1, max(0, remaining / exit))
    return arrival(at: location) * end * end * (3 - 2 * end)
  }
}
