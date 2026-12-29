import AksaraKit
import SwiftUI

/// Optional on-device material adjustments. The 65 scenes work independently of model availability.
struct Direction: Sendable {
  let hue, energy, lobes, geometry, type: Int
  init(_ values: [Int]) {
    hue = values[0]
    energy = values[1]
    lobes = values[2]
    geometry = values[3]
    type = values[4]
  }
}

/// A small, device-only preference model. Store scene numbers, never a listening log.
struct SceneBook: Codable, Sendable {
  var favorites = Set<Int>()
  var excluded = Set<Int>()
  var groups = [String: Set<Int>]()
  var active = ""
  var votes = [Int: Double]()
  init() {}
  init(_ json: String) {
    self = (try? JSONDecoder().decode(Self.self, from: Data(json.utf8))) ?? Self()
  }
  var json: String { (try? String(decoding: JSONEncoder().encode(self), as: UTF8.self)) ?? "" }
  var pool: Set<Int> {
    let all = Set(Edition.allCases.map(\.rawValue)).subtracting(excluded)
    let requested = active == "♥" ? favorites : groups[active] ?? []
    let choices = all.intersection(requested)
    return choices.isEmpty ? all : choices
  }
  mutating func learn(_ scene: Edition, _ signal: Double) {
    // Transfer a small part of the rating to scenes with related material, pace and mood.
    for item in Edition.allCases {
      var proximity =
        (item.group == scene.group ? 0.35 : 0) + (item.plate.mood == scene.plate.mood ? 0.23 : 0)
      if item == scene { proximity = 1 }
      let related = proximity * (1 - abs(item.plate.pace - scene.plate.pace))
      let old = votes[item.rawValue, default: 0]
      votes[item.rawValue] = max(-1, min(1, old * 0.94 + signal * related))
    }
  }
  mutating func rate(_ scene: Edition, favorite: Bool) {
    let id = scene.rawValue
    if favorite {
      if favorites.remove(id) == nil {
        favorites.insert(id)
        excluded.remove(id)
        learn(scene, 0.68)
      } else {
        learn(scene, -0.31)
      }
    } else if excluded.remove(id) != nil {
      learn(scene, 0.25)
    } else if excluded.count < Edition.allCases.count - 1 {
      excluded.insert(id)
      favorites.remove(id)
      learn(scene, -0.72)
    }
    if active == "♥" && favorites.isEmpty {
      active = ""
    } else if let ids = groups[active], ids.subtracting(excluded).isEmpty {
      active = ""
    }
  }
}

struct ArtReading: Sendable {
  typealias Mood = SongReading.Mood
  var theme: Mood
  var group: Int
  var hues: [Int]
  var energy: Double
  var sentiment: Double
  var lines: [Mood?]
  var feeling: [Double]
  var similarity: [Double]
  var source: String
  // An ephemeral local identifier, never sent to either lyric or playback service.
  var identity: Int
  var setting: [Double] = []
}

struct StageDesign: Sendable {
  var analysis: ArtReading?
  // The current lighting belongs to the revealed set. A model that finishes
  // after reveal may direct the words without changing the visible colours.
  private(set) var usesAnalyzedPalette = false
  var pair: ScenePair
  private var onLocation = false
  var edition: Edition { onLocation ? pair.worldPrint : pair.gallery }
  func forWorld() -> Self {
    var copy = self
    copy.onLocation = true
    return copy
  }
  mutating func interpret(_ reading: ArtReading) {
    analysis = reading
    guard !reading.hues.isEmpty else { return }
    usesAnalyzedPalette = true
    // Hue interpolation must take the short way round the wheel, especially red.
    let cover = hues
    hues = reading.hues.enumerated().map { i, hue in
      guard !cover.isEmpty else { return hue }
      let delta = (cover[i % cover.count] - hue + 540) % 360 - 180
      return (hue + Int(Double(delta) * (i == 0 ? 0.39 : 0.18)) + 360) % 360
    }
    direction = Direction([
      hues.dropFirst().first ?? hues.first ?? direction.hue, Int(reading.energy * 100),
      4 + reading.group, reading.theme.rawValue % 6,
      reading.group % 4,
    ])
  }
  mutating func preserveSet(_ displayed: StageDesign, lighting: Bool) {
    pair = displayed.pair
    pace = displayed.pace
    if lighting {
      contrast = displayed.contrast
      hues = displayed.hues
      direction = displayed.direction
      usesAnalyzedPalette = displayed.usesAnalyzedPalette
    }
  }
  var seed: Int
  var hues: [Int] = []
  var contrast: Double = 0.5
  var titleMood: SongReading.Mood?
  var pace = 0.45
  var direction: Direction
  init(seed: Int) {
    self.seed = seed
    let choice = Edition.allCases[seed % Edition.allCases.count]
    let provisional = ScenePair.primary(choice)
    pair = provisional.world.automatic ? provisional : .primary(.tower)
    direction = Direction([seed % 360, 45, 5 + seed % 7, seed % 6, seed % 4])
  }
  init(pair: ScenePair) {
    self.init(seed: pair.worldPrint.rawValue)
    self.pair = pair
  }
  init(song: Recording) {
    let key =
      song.id.isEmpty
      ? Recording.key(song.artist) + "|" + Recording.key(song.title) : song.id
    self.init(seed: key.utf8.reduce(0) { ($0 * 131 + Int($1)) % 16_777_213 })
    titleMood = SongReading.titleMood(song.title)
  }
  /// The same Spotify ID and timed text must give every live viewer the same pair.
  /// Cover contrast and recent plays are local to a device. Neither gets a vote.
  /// Only an actual interpretation can lock the set, never the opening placeholder.
  func playback(
    reading: SongReading?, local: ArtReading?, displayed: StageDesign?, revealed: Bool
  ) -> Self {
    var style = self
    if let local { style.interpret(local) }
    if let displayed, displayed.seed == seed, let previous = displayed.analysis, let local,
      previous.identity == local.identity
    {
      style.preserveSet(displayed, lighting: revealed || previous.source != local.source)
    } else {
      var ranking = StageDesign(seed: seed)
      ranking.titleMood = titleMood
      ranking.analysis = local
      ranking.select(reading, avoiding: [], playback: true)
      style.pair = ranking.pair
      style.pace = ranking.pace
    }
    return style
  }

  // Keep phase stable if a material adjustment arrives during a song.
  var speed: Double { 0.08 + 0.161 * pace }

  /// Rank every work against cadence, lyric imagery and contrast. Keep enough variation
  /// to give songs with the same cover and similar timing different directions.
  mutating func select(
    _ reading: SongReading?, avoiding recent: [Int], book: SceneBook = SceneBook(), remix: Int = 0,
    skip: Int? = nil, previousWorldGroup: Int? = nil, playback: Bool = false
  ) {
    pace = min(
      1, 0.67 * (reading?.pace ?? 0.42) + 0.19 * contrast + 0.14 * (reading?.repetition ?? 0.3))
    if let analysis { pace = 0.65 * pace + 0.35 * analysis.energy }
    var best = -Double.infinity
    let pool = book.pool
    let cues = analysis?.setting ?? []
    // Distress and horror need explicit evidence. Never pick these from
    // sentiment, cover colour or the seeded tie-breaker alone.
    let eligible = ScenePair.all.filter {
      $0.world.automatic || (!book.active.isEmpty && pool.count == 1)
        || (cues.indices.contains($0.id) && cues[$0.id] >= 2)
    }
    let permitted = pool.intersection(eligible.map { $0.gallery.rawValue })
    let candidates = permitted.count > 1 ? permitted.subtracting([skip ?? -1]) : permitted
    let avoid = recent.suffix(max(0, candidates.count - 1))
    let fresh = candidates.subtracting(avoid)
    let available = eligible.filter { fresh.contains($0.gallery.rawValue) }
    // Use the recording to vary close matches instead of skipping a different
    // set of recent songs on every screen. Keep strong location cues decisive.
    let variation = analysis == nil ? 0.65 : playback && (cues.max() ?? 0) < 1.8 ? 0.57 : 0.18
    let polarity = analysis?.sentiment ?? 0
    let compatible = available.filter { match in
      if polarity < -0.27 { return match.valence <= 0.10 }
      if polarity > 0.27 { return match.valence >= -0.10 }
      return true
    }
    // Two fresh prints can still project onto the same horizon. Change the
    // architecture between songs, after respecting mood and any pinned collection.
    let choices = compatible.isEmpty ? available : compatible
    let alternate = choices.filter { $0.world.group != previousWorldGroup }
    for match in alternate.isEmpty ? choices : alternate {
      let item = match.gallery
      let plate = item.plate
      let random =
        Double(
          ((seed + 9176 + (remix % 139_729) * 3529) * (item.rawValue + 41) * 48271 + item.rawValue
            * item.rawValue * 997)
            % 104729) / 104729
      let theme = max(reading?.themes[plate.mood] ?? 0, reading?.themes[match.motif] ?? 0)
      let affinity = theme * 0.51 + (titleMood == plate.mood || titleMood == match.motif ? 0.42 : 0)
      let mismatch = abs(plate.pace - pace)
      let repeatCost =
        avoid.contains(item.rawValue)
        ? 4.0
        : (recent.suffix(2).contains { Edition(rawValue: $0)?.group == item.group } ? 0.42 : 0)
      let learned =
        book.votes[item.rawValue, default: 0] * 0.29
        + (book.favorites.contains(item.rawValue) ? 0.14 : 0)
      let insight = analysis.map(match.affinity) ?? 0
      let score =
        insight + (analysis == nil ? affinity : affinity * 0.54) + learned + variation * random
        - mismatch * 1.18 - repeatCost
      if score > best {
        best = score
        pair = match
      }
    }
  }
}

extension Color {
  init(pigment: Int) {
    self.init(
      red: Double(pigment >> 16 & 255) / 255, green: Double(pigment >> 8 & 255) / 255,
      blue: Double(pigment & 255) / 255)
  }
}

struct StageColors {
  static let names = ["Auto", "Prism", "Lagoon", "Ember", "Orchid"]
  var ground, core, flame, ice, glint, pearl: Color
  func warmed() -> Self {
    var tones = self
    tones.pearl = Color(pigment: 0xd6bfab)
    tones.glint = Color(pigment: 0xd49b6c)
    tones.daylight = false
    return tones
  }
  var daylight = false
  init(hues: [Int]) {
    func hue(_ i: Int, _ s: Double, _ b: Double) -> Color {
      let hue = hues.isEmpty ? [242, 314, 29][i] : hues[i % hues.count]
      return Color(hue: Double(hue) / 360, saturation: s, brightness: b)
    }
    ground = hue(0, 0.56, 0.095)
    core = hue(0, 0.72, 0.6)
    flame = hue(1, 0.69, 0.98)
    ice = hue(2, 0.48, 1)
    glint = hue(2, 0.22, 1)
    pearl = hue(0, 0.09, 1)
  }
  init(_ name: String, custom: String, seed: Int) {
    let user = custom.split(separator: ",").compactMap { Int($0) }.filter { (0...360).contains($0) }
    let hues = [[242, 314, 29], [201, 172, 40], [14, 346, 41], [275, 333, 205]]
    let i = Self.names.firstIndex(of: name) ?? 0
    self.init(hues: name == "Custom" && user.count == 3 ? user : hues[i == 0 ? seed % 4 : i - 1])
  }
  init(style: StageDesign) {
    let plate = style.edition.plate
    let pigments = plate.pigments
    let light = style.edition.daylight
    daylight = light
    ground = Color(pigment: pigments[0])
    func dye(_ index: Int, _ mix: Double) -> Color {
      let pigment = pigments[index]
      let rgb = [16, 8, 0].map { Double((pigment >> $0) & 255) / 255 }
      let h =
        Double(
          style.hues.isEmpty ? style.direction.hue : style.hues[(index - 1) % style.hues.count])
        / 60
      func channel(_ i: Int, _ phase: Double) -> Double {
        let color = max(0, min(1, abs((h + phase).truncatingRemainder(dividingBy: 6) - 3) - 1))
        let tint = (0.25 + 0.75 * color) * (rgb.max() ?? 1)
        let amount =
          style.hues.isEmpty ? 0.09 : style.usesAnalyzedPalette ? min(0.68, mix * 2.35) : mix
        return rgb[i] * (1 - amount) + amount * tint
      }
      return Color(red: channel(0, 0), green: channel(1, 4), blue: channel(2, 2))
    }
    core = dye(1, 0.29)
    flame = dye(2, 0.26)
    ice = dye(3, 0.19)
    if !light {
      glint = dye(3, 0.19)
    } else if style.usesAnalyzedPalette, let hue = style.hues.dropFirst().first {
      glint = Color(hue: Double(hue) / 360, saturation: 0.65, brightness: 0.39)
    } else {
      glint = Color(pigment: 0x392232)
    }
    pearl = Color(pigment: light ? 0x171626 : 0xfff9ea)
  }
  func paint(_ amount: Double) -> LinearGradient {
    let x = amount * 1.6 - 0.3
    return LinearGradient(
      colors: [pearl, pearl, glint, pearl, pearl], startPoint: UnitPoint(x: x - 0.9, y: 0),
      endPoint: UnitPoint(x: x + 0.9, y: 1))
  }
}
