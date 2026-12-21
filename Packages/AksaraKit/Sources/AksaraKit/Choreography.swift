import Foundation

/// A plan in song time. No animation timers, playback mutations or audio analysis.
public struct Choreography: Sendable {
  public enum Gesture: Int, Sendable, CaseIterable {
    case suspended, tide, rising, rush, unfolding, falling, orbit, gathering
  }
  public struct Token: Sendable {
    public let text: String
    public let offset: Int
    /// A parenthesized answer in a line with a separate lead vocal.
    public let backing: Bool
    public let start: Micros?
    public let end: Micros?
  }
  public let tokens: [Token]
  public let feature: Int
  public let gesture: Gesture
  public let rapid: Bool
  public let han: Bool
  public let variation: Int
  public let hook: Bool
  public let duration: Double
  public let enter, release: Double
  public let response: Double
  public let sharedPrefix: Int

  private static let weak: Set<String> = Set(
    "a the at of in on is are from that this and or to it if for an but i we you my me your when with as de un di la le yang dan between among through within beneath above under behind before toward towards without into onto than because akan untuk pada dalam juga dari dengan tanpa atau tapi kita adalah seperti ini itu ada saja jika masih"
      .split(separator: " ").map(String.init))
  // Keep the printed characters and span positions intact. Only balanced groups
  // with an actual lead outside the group get a second voice. A whole cue sung
  // in parentheses is still the lead, as is a line with an unmatched opener.
  private static func backingMask(_ text: [Character]) -> [Bool] {
    let pairs: [Character: Character] = ["(": ")", "（": "）", "[": "]", "［": "］"]
    var stack = [(offset: Int, close: Character)]()
    var mask = Array(repeating: false, count: text.count)
    for (i, c) in text.enumerated() {
      if let close = pairs[c] {
        stack.append((i, close))
      } else if let last = stack.last, c == last.close {
        stack.removeLast()
        if stack.isEmpty && i > last.offset + 1 {
          for j in last.offset...i { mask[j] = true }
        }
      }
    }
    if !text.indices.contains(where: { !mask[$0] && (text[$0].isLetter || text[$0].isNumber) }) {
      return Array(repeating: false, count: text.count)
    }
    return mask
  }

  public init(
    cue: Cue, line: SongReading.Line, section: Journey.Section, previous: String? = nil, seed: Int,
    theme: SongReading.Mood? = nil, sentiment: Double = 0
  ) {
    let seconds = Double(cue.end - cue.start) / 1e6
    duration = seconds
    let characters = Array(cue.text)
    func eastAsian(_ c: Character) -> Bool {
      c.unicodeScalars.allSatisfy {
        (0x3040...0x30ff).contains($0.value) || (0x3400...0x9fff).contains($0.value)
      }
    }
    // Keep Latin runs in a bilingual verse unbroken, even where a timed
    // source put no space between the two scripts.
    let ideographs =
      characters.contains(where: eastAsian)
      && characters.allSatisfy { $0.isWhitespace || $0.isPunctuation || eastAsian($0) }
    han = ideographs
    // English and other spaced languages are measured in complete shaped words.
    // Mark the sung region using the source indices before trimming whitespace.
    let backing = Self.backingMask(characters)
    var parts = [Token]()
    var times = [(Micros, Micros)?](repeating: nil, count: characters.count)
    var k = 0
    for span in cue.spans {
      for _ in span.text where k < times.count {
        times[k] = (span.start, span.end)
        k += 1
      }
    }
    var i = 0
    while i < characters.count {
      if characters[i].isWhitespace {
        i += 1
        continue
      }
      let first = i
      i += 1
      if !ideographs && !eastAsian(characters[first]) {
        // A repeated, hyphenated vocal can fill an entire line. Let the composer
        // wrap it between syllables, retaining the printed hyphen and timestamps.
        while i < characters.count && !characters[i].isWhitespace && !eastAsian(characters[i])
          && backing[first] == backing[i]
        {
          if characters[i - 1] == "-" && i - first >= 3 { break }
          i += 1
        }
      }
      parts.append(
        Token(
          text: String(characters[first..<i]), offset: first, backing: backing[first],
          start: times[first]?.0,
          end: times[i - 1]?.1))
    }
    tokens = parts
    let normalized = parts.map { $0.text.lowercased().filter(\.isLetter) }
    let prev =
      previous?.lowercased().split(whereSeparator: \.isWhitespace).map {
        String($0.filter(\.isLetter))
      } ?? []
    var common = 0
    if !ideographs {
      for pair in zip(prev, normalized) {
        if pair.0 != pair.1 { break }
        common += 1
      }
    }
    sharedPrefix = common
    var lead = 0
    var best = -Double.infinity
    for (j, word) in parts.enumerated() where !word.backing {
      let key = normalized[j]
      var score = 0.135 * Double(min(8, key.count))
      if Self.weak.contains(key) { score -= 1.9 }
      if let mood = SongReading.titleMood(word.text) { score += mood == line.mood ? 2.6 : 1.7 }
      if word.offset == line.accent { score += Self.weak.contains(key) ? 0.45 : 2.8 }
      if j == parts.count - 1 { score += 0.26 }
      if j < common && common < parts.count { score -= 1.1 }
      if let a = word.start, let b = word.end { score += min(1, Double(b - a) / 1e6) }
      if normalized[j].isEmpty && !word.text.contains(where: \.isNumber) { score -= 12 }
      if score > best {
        lead = j
        best = score
      }
    }
    feature = lead
    let signature = (cue.phrasing.shape + abs(seed % 997) * 17) % 997
    variation = signature
    hook = section == .chorus || line.refrain
    // A long line held for six seconds has time to travel. Only compress
    // the gesture when the actual reading window is short.
    let density = Double(characters.count) / max(0.1, seconds)
    let dense =
      seconds < 1.26 || (seconds < 2.1 && parts.count > 6)
      || (seconds < 2.75 && density > 23)
    rapid = dense
    if dense {
      gesture = .rush
    } else if hook {
      gesture = [.orbit, .unfolding, .gathering][signature % 3]
    } else {
      switch line.mood ?? theme {
      case .water: gesture = .tide
      case .night: gesture = .orbit
      case .longing: gesture = .falling
      case .earth: gesture = .unfolding
      case .force, .city: gesture = .rush
      case .warmth: gesture = .gathering
      case .quiet: gesture = .suspended
      case .flight: gesture = .rising
      case nil: gesture = Gesture.allCases[signature % Gesture.allCases.count]
      }
    }
    response = min(
      1, max(0.12, 0.27 + line.intensity * 0.57 + (hook ? 0.21 : 0) + sentiment * 0.18))
    let span = dense ? min(0.095, seconds * 0.12) : min(1.08, seconds * 0.225)
    enter = span
    release = dense ? min(0.07, seconds * 0.09) : min(0.56, seconds * 0.128)
  }

  public static func eligible(_ cue: Cue) -> Bool {
    guard cue.text.count <= 100, !cue.text.contains("\n"), !cue.text.contains("\t"),
      !cue.text.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation })
    else { return false }
    // Bi-directional and connected scripts stay with the native full-line shaper.
    return cue.text.unicodeScalars.allSatisfy {
      switch $0.value {
      case 0...0x052F, 0x1E00...0x206F, 0x3000...0x30FF, 0x3400...0x9fff, 0xAC00...0xD7A3,
        0xFF00...0xFFEF:
        return true
      default: return false
      }
    }
  }
  /// Move the light under the words across a single shared clock. Neither
  /// side can extend over a neighbouring fast phrase, overlap or true rest.
  public static func lightTransfer(from left: Cue, to right: Cue, at time: Micros) -> Double? {
    let gap = right.start - left.end
    guard gap >= 0, gap <= 120_000, left.end - left.start >= 1_650_000,
      right.end - right.start >= 1_650_000
    else { return nil }
    let start = left.end - 395_000
    let end = right.start + 485_000
    guard start <= time && time <= end else { return nil }
    return Double(time - start) / Double(end - start)
  }

  public static func transfer(from left: Cue, to right: Cue, at time: Micros) -> Double? {
    let gap = right.start - left.end
    guard gap >= 0, gap <= 620_000, left.end - left.start >= 1_480_000,
      right.end - right.start >= 1_480_000
    else { return nil }
    let start = left.end - min(560_000, (left.end - left.start) * 128 / 1000)
    let end = right.start + min(810_000, (right.end - right.start) * 185 / 1000)
    guard start <= time && time <= end else { return nil }
    return Double(time - start) / Double(end - start)
  }
}

// Choose one transition at each boundary. Both sides use the same decision.
// A track has a small family of related moves. Consecutive phrases vary the
// move, and a familiar refrain remembers its entrance, even after a seek.
public enum Passage: Int, Sendable, CaseIterable {
  case cut, hinge, sweep, float, lens, split, trace, ink
}
public struct PassageScore: Sendable {
  public let joins: [Passage]
  public init(cues: [Cue], journey: Journey, seed: Int) {
    let families: [[Passage]] = [
      [.float, .trace, .lens, .sweep], [.sweep, .hinge, .split, .trace],
      [.lens, .trace, .float, .hinge], [.split, .cut, .sweep, .lens],
      [.trace, .sweep, .float, .split], [.hinge, .lens, .sweep, .cut],
    ]
    let family = families[abs(seed % families.count)]
    var entries = [Passage]()
    var refrain = [String: Passage]()
    var lastCloud = -6
    for (i, cue) in cues.enumerated() {
      let role = journey.lines[i]
      let next = (cue.phrasing.shape + abs(seed % 29) + i * 3) % family.count
      let rapid =
        cue.end - cue.start < 1_400_000
        || (i > 0 && cues[i - 1].end - cues[i - 1].start < 1_200_000)
      var move = family[next]
      if rapid {
        move = i % 3 == 0 && cue.end - cue.start > 850_000 ? .sweep : .cut
      } else if let repeatMove = refrain[cue.motif], repeatMove != entries.last {
        move = repeatMove
      } else if i > 0 && i - lastCloud >= 6 && (i + abs(seed % 7)) % 7 == 0
        && cue.end - cue.start > 2_100_000 && cues[i - 1].end - cues[i - 1].start > 2_100_000
        && cue.start - cues[i - 1].end <= 320_000
      {
        move = .ink
        lastCloud = i
      } else if move == entries.last {
        move = family[(next + 1) % family.count]
      }
      if !rapid && move == .cut {
        move = entries.last == .hinge ? .trace : .hinge
      }
      if role == .chorus && move != .ink && move != .cut && refrain[cue.motif] == nil {
        refrain[cue.motif] = move
      }
      entries.append(move)
    }
    entries.append(.float)
    joins = entries
  }
}
