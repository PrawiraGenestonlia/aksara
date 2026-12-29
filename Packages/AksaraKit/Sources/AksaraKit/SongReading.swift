import Foundation

/// Computed once on lyric import. These are properties of the writing and timing,
/// not measurements of the recording or a claim to know its BPM.
public struct SongReading: Sendable {
  public enum Mood: Int, CaseIterable, Sendable {
    case night, water, earth, longing, warmth, force, flight, city, quiet
    fileprivate var terms: String {
      switch self {
      case .night:
        "night moon stars star midnight sky dream darkness malam bintang bulan mimpi nuit noche luna 夜 月 星 夢 梦 天空 闇 밤 달 별"
      case .water:
        "rain water ocean tears river waves sea tide crying hujan laut air sungai ombak pluie mer mar agua 雨 海 水 淚 泪 浪 河 雪 바다 비"
      case .earth:
        "flower leaves fields forest mountains garden tree spring bloom sun bunga pohon taman gunung senja fleur sol 花 林 春 葉 叶 山 風 风 나무 꽃"
      case .longing:
        "lost lonely goodbye alone leave miss pain broken never hurt gone sorry empty sendiri pergi rindu luka hilang sepi adieu triste 想念 孤 寂 傷 伤 痛 忘 離 离 別 别 等 錯 错 그리워 이별"
      case .warmth:
        "love kiss hold heart light warm home together forever golden cinta hati sayang cahaya peluk kasih amor amour 愛 爱 心 抱 吻 暖 光 幸福 사랑 빛"
      case .force:
        "fire burn run wild fight scream louder dance break jump fast rush api lari menari fuego feu 火 燒 烧 跑 狂 舞 衝 冲 喊 불 춤"
      case .flight:
        "fly wing wings falling fall cloud clouds feather birds free fade wind open terbang burung angin langit bebas ciel 飛 飞 翅 風 风 雲 云 鳥 鸟 自由 空 구름 하늘"
      case .city:
        "street streets car train city lights neon drive road town window jalan kota kereta lampu rue ville calle 街 路 城 燈 灯 車 车 窗 都市 도시"
      case .quiet:
        "quiet still slow wait breath breathe hush silence sleep stay whisper soft calm silent pelan sunyi diam tenang tidur doucement silencio 靜 静 安 靜 睡 輕 轻 慢 低 眠 고요"
      }
    }
  }

  public struct Line: Sendable {
    public let mood: Mood?
    public let intensity: Double
    public let refrain: Bool
    public let opening: Bool
    public let accent: Int?
  }
  public let lines: [Line]
  public let pace, repetition: Double
  public let themes: [Mood: Double]

  private static let lexicon: [String: Mood] = {
    var map: [String: Mood] = [:]
    for mood in Mood.allCases {
      for word in mood.terms.split(separator: " ") { map[String(word)] = mood }
    }
    return map
  }()
  private static func signals(_ text: String) -> ([Mood: Int], Int?) {
    let normalized = text.lowercased()
    var hits: [Mood: Int] = [:]
    var accent: Int?
    for word in normalized.split(whereSeparator: { !$0.isLetter }) {
      if let mood = lexicon[String(word)] { hits[mood, default: 0] += 1 }
    }
    if normalized.utf8.count != normalized.count {
      var previous = ""
      for (i, c) in normalized.enumerated() {
        let letter = String(c)
        if !c.isASCII, let mood = lexicon[previous + letter] ?? lexicon[letter] {
          hits[mood, default: 0] += 1
          if accent == nil { accent = i }
        }
        previous = letter
      }
    }
    return (hits, accent)
  }
  public static func titleMood(_ title: String) -> Mood? {
    strongest(signals(title).0)
  }
  private static func strongest(_ hits: [Mood: Int]) -> Mood? {
    Mood.allCases.filter { hits[$0] != nil }.max { hits[$0, default: 0] < hits[$1, default: 0] }
  }

  init(_ cues: [Cue]) {
    let frequencies = Dictionary(grouping: cues, by: \.motif).mapValues(\.count)
    var lastEnd: Micros = -2_000_000
    var weights: [Mood: Double] = [:]
    var speeds: [Double] = []
    var repeats = 0
    var result: [Line] = []
    // The last inferred end in each voice is capped by the player's track
    // duration. Desktop may round that value. Estimate only the reading from
    // the preceding cadence and keep every playback timestamp untouched.
    var last = [String: Int]()
    for i in cues.indices { last[cues[i].lane] = i }
    var previous = [String: Micros]()
    for (i, cue) in cues.enumerated() {
      let onset = previous.updateValue(cue.start, forKey: cue.lane)
      let tail = cue.inferred && last[cue.lane] == i
      let span =
        tail ? min(8_000_000, onset.map { cue.start - $0 } ?? 4_000_000) : cue.end - cue.start
      let seconds = Double(span) / 1e6
      let refrain = (frequencies[cue.motif] ?? 0) > 1 && cue.motif.count >= 2
      if refrain { repeats += 1 }
      let (hits, accent) = Self.signals(cue.text)
      for (mood, count) in hits {
        weights[mood, default: 0] += Double(count) / sqrt(Double(cue.occurrence))
      }
      let mood = Self.strongest(hits)
      let units = cue.text.split(whereSeparator: \.isWhitespace)
      let syllables =
        cue.phrasing.han || (units.count <= 1 && !cue.phrasing.individualLetters)
        ? Double(cue.motif.count) : Double(units.count) * 1.45
      let articulation = min(1, syllables / max(seconds, 0.4) / 5)
      let rate = min(1, max(0, (5.6 - seconds) / 4.4))
      let speed = 0.53 * rate + 0.47 * articulation
      speeds.append(speed)
      let emphatic = cue.text.contains("!") || cue.text.contains("！") || mood == .force
      let intensity = min(1, speed * 0.69 + (refrain ? 0.19 : 0) + (emphatic ? 0.28 : 0))
      result.append(
        Line(
          mood: mood, intensity: intensity, refrain: refrain,
          opening: cue.start - lastEnd > 1_200_000, accent: accent))
      lastEnd = cue.end
    }
    lines = result
    pace = speeds.isEmpty ? 0.45 : speeds.sorted()[speeds.count / 2]
    repetition = Double(repeats) / Double(max(1, cues.count))
    let peak = max(2, weights.values.max() ?? 0)
    themes = weights.mapValues { $0 / peak }
  }
}
