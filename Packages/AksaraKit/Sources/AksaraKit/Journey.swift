import Foundation

/// Build the director's timeline once. Distinct repeat *sequences* are stronger
/// evidence of a chorus than a single repeated interjection.
public struct Journey: Sendable {
  public enum Section: String, Sendable, CaseIterable {
    case intro, verse, lift, chorus, bridge, interlude, outro
    var light: Double {
      switch self {
      case .intro: 0.10
      case .verse: 0.34
      case .lift: 0.64
      case .chorus: 0.94
      case .bridge: 0.19
      case .interlude: 0.53
      case .outro: 0.08
      }
    }
  }
  public struct Mark: Sendable {
    public let time: Micros
    public let section: Section
  }
  public struct Frame: Sendable {
    public let section: Section
    public let light, turn, progress: Double
    public var reprise = false
    public static let neutral = Frame(section: .verse, light: 0.35, turn: 0, progress: 0.5)
  }
  public let marks: [Mark]
  public let lines: [Section]
  /// The same lyric earns the accent on its return. Do not promote every line
  /// of a repeated stanza, or a run of repeated interjections.
  public enum Accent: Int, Sendable {
    case plain = 2
    case statement, returnPhrase
  }
  public let accents: [Accent]
  private let firstReturn: Micros
  let end: Micros

  init(cues: [Cue], reading: SongReading, duration: Micros) {
    end = duration
    let n = cues.count
    var tags = Array(repeating: Section.verse, count: n)
    var pairs = [String: [Int]]()
    for i in cues.indices where i + 1 < n && cues[i + 1].start - cues[i].end < 2_000_000 {
      if reading.lines[i].refrain && reading.lines[i + 1].refrain {
        pairs[cues[i].motif + "\u{1f}" + cues[i + 1].motif, default: []].append(i)
      }
    }
    for group in pairs.values where group.count > 1 {
      for i in group {
        tags[i] = .chorus
        tags[i + 1] = .chorus
      }
    }
    for i in cues.indices where reading.lines[i].refrain && tags[i] == .verse {
      if cues[i].motif.count >= 4
        && (pairs.isEmpty || cues[i].occurrence > 1 || reading.lines[i].intensity > 0.68)
      {
        tags[i] = .chorus
      }
    }
    if let first = tags.firstIndex(of: .chorus), let last = tags.lastIndex(of: .chorus) {
      // The contrasting passage before the final reprise.
      if n >= 9 && last - first >= 5 {
        var stop = last
        while stop > first && tags[stop - 1] == .chorus { stop -= 1 }
        if stop > first + 2 && stop * 2 >= n {
          for i in max(first + 1, stop - 4)..<stop where tags[i] == .verse { tags[i] = .bridge }
        }
      }
      for i in cues.indices where tags[i] == .chorus && i > 0 && tags[i - 1] == .verse {
        if cues[i].start - cues[i - 1].end < 2_000_000 { tags[i - 1] = .lift }
      }
    } else if n >= 8 {
      // Instrumental contrast and a single crest still work for through-composed songs.
      let peak =
        (n / 3..<n - 1).max { reading.lines[$0].intensity < reading.lines[$1].intensity } ?? n / 2
      tags[peak - 1] = .lift
      tags[peak] = .chorus
      if peak + 2 < n - 1 { tags[peak + 2] = .bridge }
    }
    if n >= 4, tags[0] == .verse, cues[0].start < 1_500_000 { tags[0] = .intro }
    if n >= 4, tags[n - 1] == .verse { tags[n - 1] = .outro }
    lines = tags
    var accents = Array(repeating: Accent.plain, count: n)
    var chosen = Set<String>()
    var last: Micros = -5_000_000
    var cursor = 0
    while cursor < n {
      guard tags[cursor] == .chorus else {
        cursor += 1
        continue
      }
      let start = cursor
      while cursor < n && tags[cursor] == .chorus { cursor += 1 }
      let candidates = (start..<cursor).filter {
        cues[$0].end - cues[$0].start >= 1_480_000 && cues[$0].motif.count >= 3
          && cues[$0].start - last >= 4_800_000
      }
      func weight(_ i: Int) -> Double {
        let cue = cues[i]
        let held = min(1, Double(cue.end - cue.start) / 4_200_000)
        return held + (chosen.contains(cue.motif) ? 4 : 0)
          + (reading.lines[i].refrain ? 1 : 0) + 0.45 * reading.lines[i].intensity
          - Double(max(0, cue.text.count - 32)) / 32
      }
      if let i = candidates.max(by: { weight($0) < weight($1) }) {
        accents[i] = chosen.insert(cues[i].motif).inserted ? .statement : .returnPhrase
        last = cues[i].start
      }
    }
    self.accents = accents
    firstReturn = accents.firstIndex(of: .returnPhrase).map { cues[$0].start } ?? .max
    var events = [Mark(time: 0, section: .intro)]
    func mark(_ t: Micros, _ role: Section) {
      guard let last = events.last, last.section != role else { return }
      if last.time == t { events.removeLast() }
      events.append(Mark(time: t, section: role))
    }
    var previous: Micros = 0
    for i in cues.indices {
      let cue = cues[i]
      if i > 0 && cue.start - previous > 1_800_000 { mark(previous, .interlude) }
      if i == 0 || cue.start > cues[i - 1].start { mark(cue.start, tags[i]) }
      previous = max(previous, cue.end)
    }
    if previous < duration { mark(previous, .outro) }
    marks = events
  }

  /// Seekable, bounded interpolation between camera positions. Never integrate frame deltas.
  public func frame(at time: Micros) -> Frame {
    let t = max(0, min(end, time))
    var lo = 0
    var hi = marks.count
    while lo + 1 < hi {
      let m = (lo + hi) / 2
      if marks[m].time <= t { lo = m } else { hi = m }
    }
    let current = marks[lo]
    let prev = marks[max(0, lo - 1)]
    let stop = lo + 1 < marks.count ? marks[lo + 1].time : end
    let width = Double(max(1, stop - current.time))
    let elapsed = Double(t - current.time)
    let progress = min(1, elapsed / width)
    let a = min(1, elapsed / min(width * 0.78, 2_600_000))
    let mix = a * a * (3 - 2 * a)
    func angle(_ role: Section) -> Double {
      switch role {
      case .bridge: -1
      case .intro, .outro: -0.5
      case .chorus: 1
      case .lift, .interlude: 0.45
      case .verse: 0
      }
    }
    func source(_ mark: Mark) -> Double {
      mark.time >= firstReturn && mark.section == .chorus ? 1 : mark.section.light
    }
    let light = source(prev) * (1 - mix) + source(current) * mix
    let reprise = t >= firstReturn && current.section == .chorus
    return Frame(
      section: current.section, light: light,
      turn: angle(prev.section) * (1 - mix) + angle(current.section) * mix, progress: progress,
      reprise: reprise)
  }
}

public enum RoomMode: String, CaseIterable, Sendable {
  case gallery = "Gallery"
  case world = "World"
  case midnight = "Midnight"
  public var next: Self {
    switch self {
    case .gallery: .world
    case .world: .midnight
    case .midnight: .gallery
    }
  }
  public var intensity: Double {
    switch self {
    case .gallery: 1
    case .world: 0.78
    case .midnight: 0.45
    }
  }
}

public struct LyricWorld: RawRepresentable, Hashable, CaseIterable, Sendable, Identifiable {
  public let rawValue: Int
  public var id: Int { rawValue }
  public var group: Int { rawValue / 6 }
  public var name: String { Self.names[rawValue] }
  public var icon: String { Self.icons[group] }
  public static let groups = [
    "Coasts", "Streets", "Gardens", "Live", "Orbit", "Desert", "Alpine", "Deep sea", "Windows",
    "Sky", "Light",
  ]
  static let icons = [
    "water.waves", "building.2.fill", "leaf.fill", "music.note", "moon.stars.fill", "sun.haze.fill",
    "mountain.2.fill", "fish.fill", "window.vertical.closed", "cloud.fill", "sparkles",
  ]
  static let names = [
    "Afterglow Beach", "Midnight Harbour", "Palm Cove", "Lighthouse Bay", "The Jetty",
    "Island Chain", "Neon Avenue", "Last Tram", "Sector Nine", "Lantern Gate", "Blue Tunnel",
    "Departure Lane", "Firefly Garden", "Cherry Blossom", "Bamboo Walk", "Sunlit Pines",
    "Pollen Drift", "Lotus Pond", "The Main Stage", "Desert Festival", "Velvet Theatre",
    "Mirror Ball", "Laser Hall", "Last Broadcast", "Lunar Surface", "Rings of Ice", "Total Eclipse",
    "Northern Lights", "Station Window", "Meteor Shower", "Wind Carved", "Valley of Kings",
    "Red Mesa", "Wind Farm", "Cactus Ridge", "The Monolith", "First Snow", "Cable Car",
    "Glacier Lake", "The Observatory", "Winter Village", "Suspension Bridge", "Coral Shelf",
    "Sea Nettles", "Whale Passage", "Kelp Forest", "Sunken Temple", "Abyssal Light", "Rainy Loft",
    "Café at Dusk", "Night Express", "Glasshouse", "Motel Blinds", "Red Eye", "Balloon Valley",
    "Kite Festival", "Vapour Trails", "The Migration", "Floating Islands", "Thunderhead",
    "Last Reel", "Tidal Cathedral", "Orchard at Dawn", "Midnight Motorway",
    "Fireworks over the Bay",
  ]
  public init?(rawValue: Int) {
    guard Self.names.indices.contains(rawValue) else { return nil }
    self.rawValue = rawValue
  }
  public static let allCases = names.indices.compactMap { LyricWorld(rawValue: $0) }
  // The distressed city and undead scenes require explicit lyrical evidence or a pin.
  public var automatic: Bool { rawValue != 8 && rawValue != 23 }
}
