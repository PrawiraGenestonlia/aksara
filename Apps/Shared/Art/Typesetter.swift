import AksaraKit
import CoreText
import Foundation
import Metal
import NaturalLanguage

// Positions are in short-edge units around the middle of the screen.
// Keep these six vectors in the same order as the Metal Letter structure.
struct Letter {
  var rect, atlas, rhythm, pivot, clearance, phrase: SIMD4<Float>
}

@MainActor struct Typesetter {
  typealias V = SIMD4<Float>
  struct Outline {
    let path: CGPath
    let x: Double
  }
  private struct Word {
    let marks: [Outline]
    let rect: CGRect
    var scale: Double
    var width: Double { rect.width * scale }
    var height: Double { rect.height * scale }
  }
  struct Placement {
    let path: CGPath
    // Screen coordinates of a unit glyph's origin and its actual scale.
    let x, y, scale: Double
    let rhythm, pivot, phrase: V
    var rect: CGRect {
      let b = path.boundingBoxOfPath
      return CGRect(
        x: x + b.minX * scale, y: y - b.maxY * scale, width: b.width * scale,
        height: b.height * scale)
    }
  }
  let cue: Cue
  let plan: Choreography
  let section: Journey.Section
  let extent: CGSize
  let large: Bool
  let controls: Bool
  let mode: RoomMode
  let seed: Int
  var edition: Edition = .phases
  var accent: Journey.Accent = .plain
  var place: Int = -1
  private var scene: Bool { mode == .world && place >= 0 }
  private var starlight: Bool { place == 39 || (24...29).contains(place) }
  private var shoreline: Bool { (0...5).contains(place) }
  private var openSky: Bool { scene && (starlight || shoreline || (54...59).contains(place)) }
  private var cadence: Bool { !plan.rapid && !plan.han && plan.tokens.count >= 3 }
  // Keep the scene's negative space, but restore the changing cuts and
  // counterweights within it. An accent is a larger refrain, not a prerequisite
  // for giving the line a centre of gravity.
  private var treatment: Int { (seed + plan.variation / 7) % 6 }
  private var featured: Bool { accent != .plain && !plan.rapid }
  private var reprise: Bool { accent == .returnPhrase }
  private var arrangement: Composition {
    guard scene, !plan.han else { return edition.plate.layout }
    switch place {
    case 0, 1, 4, 13, 26, 29, 37, 49, 53: return .right
    case 2, 3, 6, 8, 16, 25, 28, 32, 39, 48, 52, 58: return .left
    case 5, 12, 14, 15, 17, 22, 24, 30, 33, 36, 42...45, 54...57: return .verse
    case 9, 18, 19, 20, 23, 35, 46: return .stack
    default: return edition.plate.layout
    }
  }
  // These are the negative spaces left by the drawings. The World shaders
  // receive a centered texture and project it onto their own surfaces.
  private var field: (cx: Double, cy: Double, width: Double) {
    if mode == .world {
      if portrait { return (0.5, 0.5, 0.752) }
      if openSky { return (0.50, 0.49, featured ? 0.772 : 0.717) }
      return (0.5, 0.50, 0.758)
    }
    if portrait { return (0.5, edition == .fan ? 0.42 : 0.48, 0.755) }
    if plan.rapid { return (0.5, 0.48, 0.78) }
    let opening = reprise ? 1.0 : featured ? 0.68 : section == .lift ? 0.30 : 0
    switch edition {
    case .fan: return (0.285 + opening * 0.054, 0.526 - opening * 0.026, 0.375 + opening * 0.112)
    case .branch: return (0.35 + opening * 0.055, 0.545, 0.49 + opening * 0.13)
    case .window: return (0.346 + opening * 0.037, 0.467, 0.488 + opening * 0.081)
    case .balance: return (0.343 + opening * 0.043, 0.51, 0.47 + opening * 0.102)
    case .frond: return (0.50, 0.51, 0.57 + opening * 0.065)
    case .bokeh: return (0.43 + opening * 0.075, 0.499, 0.65 + opening * 0.10)
    case .sea: return (0.373, 0.408, 0.54 + opening * 0.095)
    case .tide, .mountain, .forest, .skyline:
      return (0.47, 0.39 + opening * 0.056, 0.71 + opening * 0.04)
    case .vinyl, .solstice, .bloom: return (0.358 + opening * 0.10, 0.5, 0.53 + 0.18 * opening)
    case .saturn, .spiral, .lotus, .print:
      return (0.64 - opening * 0.09, 0.51, 0.53 + 0.16 * opening)
    default:
      switch arrangement {
      case .left: return (0.389 + opening * 0.076, 0.46, 0.58 + opening * 0.13)
      case .right: return (0.611 - opening * 0.076, 0.49, 0.58 + opening * 0.13)
      case .column: return (0.47, 0.5, 0.52 + opening * 0.15)
      case .verse: return (0.46, 0.47, 0.69)
      case .line: return (0.50, 0.5, 0.785)
      case .stack: return (0.5, 0.5, 0.605 + opening * 0.13)
      }
    }
  }

  private static let em = 256.0
  private static func fontFile(_ key: String) -> CTFont? {
    let url =
      Bundle.main.url(forResource: key, withExtension: "ttf", subdirectory: "Type")
      ?? URL(fileURLWithPath: "Apps/Type/" + key + ".ttf")
    guard let provider = CGDataProvider(url: url as CFURL), let face = CGFont(provider) else {
      return nil
    }
    return CTFontCreateWithGraphicsFont(face, em, nil, nil)
  }
  private static let roman = fontFile("InstrumentSerif-Regular")
  private static let italic = fontFile("InstrumentSerif-Italic")
  private static let grotesk = fontFile("Manrope")
  private static func sans(_ weight: Int) -> CTFont {
    let font = grotesk ?? CTFontCreateWithName("HelveticaNeue" as CFString, em, nil)
    let descriptor = CTFontDescriptorCreateWithAttributes(
      [kCTFontVariationAttribute: [0x7767_6874: weight]] as CFDictionary)
    return CTFontCreateCopyWithAttributes(font, em, nil, descriptor)
  }
  private static let book = sans(435)
  private static let black = sans(756)
  private static let thin = sans(305)
  private var portrait: Bool { extent.width < extent.height }
  // One family holds the song together. A hook can change its cut or weight.
  private var serif: Bool {
    if scene && (openSky || [9, 13, 17, 20, 49].contains(place)) { return true }
    return switch edition {
    case .fan, .branch, .rosette, .lotus, .sea, .window, .bloom, .snow, .print, .riso: true
    case .lens, .hall, .scan, .dots, .grid, .vinyl, .stairs, .skyline, .prism: false
    default: seed % 5 < 2
    }
  }
  private var script: NLLanguage {
    if cue.language.lowercased().contains("hant") || cue.language.lowercased().contains("tw") {
      return .traditionalChinese
    }
    return NLLanguageRecognizer.dominantLanguage(for: cue.text) ?? .simplifiedChinese
  }
  private func wordStarts(_ language: NLLanguage) -> Set<Int> {
    guard plan.han else { return [] }
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.setLanguage(language)
    tokenizer.string = cue.text
    let start = cue.text.startIndex
    return Set(
      tokenizer.tokens(for: start..<cue.text.endIndex).map {
        cue.text.distance(from: start, to: $0.lowerBound)
      })
  }
  private func shape(
    _ token: Choreography.Token, _ i: Int, _ language: NLLanguage,
    emphasized: Range<Int>
  ) -> Word? {
    let lead = emphasized.contains(i)
    let room = plan.rapid || plan.tokens.count >= 10
    let prose = treatment == 0 || treatment == 3 || plan.gesture == .suspended
    var font: CTFont
    var scale = 1.0
    var tracking = 0.0
    if plan.han {
      let name: String
      switch language {
      case .traditionalChinese:
        name =
          serif
          ? (lead ? "SongtiTC-Bold" : "SongtiTC-Regular")
          : (lead ? "PingFangTC-Semibold" : "PingFangTC-Regular")
      case .japanese:
        name =
          serif
          ? (lead ? "HiraMinProN-W6" : "HiraMinProN-W3")
          : (lead ? "HiraginoSans-W7" : "HiraginoSans-W4")
      default:
        name =
          serif
          ? (lead ? "SongtiSC-Bold" : "SongtiSC-Regular")
          : (lead ? "PingFangSC-Semibold" : "PingFangSC-Regular")
      }
      font = CTFontCreateWithName(name as CFString, Self.em, nil)
      scale = lead && !plan.rapid ? (room ? 1.13 : featured ? 1.36 : 1.24) : 1
    } else if token.backing {
      font = Self.book
      scale = plan.rapid ? 0.92 : 0.84
      tracking = 0.018
    } else if plan.rapid {
      font = lead ? Self.black : Self.book
      scale = lead ? 1.12 : 1
    } else if lead {
      let slanted =
        plan.gesture == .rising || treatment == 1 || treatment == 4 || plan.gesture == .tide
      if reprise || cue.occurrence.isMultiple(of: 2) {
        font = Self.black
      } else if slanted && token.text.count <= 14 {
        font = Self.italic ?? Self.black
      } else if treatment == 2 || treatment == 5 || room || !serif && prose {
        font = Self.black
      } else {
        font = Self.roman ?? Self.black
      }
      scale = room ? 1.46 : reprise ? 2.33 : featured || plan.hook ? 2.12 : prose ? 1.42 : 1.91
      if token.text.count > 10 { scale *= 0.84 }
      if plan.tokens.count == 1 { tracking = treatment == 2 ? 0.042 : 0.01 }
    } else {
      font =
        prose && !room
        ? (Self.roman ?? Self.book) : treatment == 5 && !large ? Self.thin : Self.book
      if !prose && !room { tracking = treatment == 1 || treatment == 4 ? 0.074 : 0.009 }
      if token.text.count <= 2 && plan.tokens.count >= 3 && !prose { scale = 0.82 }
    }
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTKernAttributeName as String): tracking * Self.em,
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: token.text, attributes: attributes))
    var outlines = [Outline]()
    var ink = CGRect.null
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
      let attrs = CTRunGetAttributes(run) as NSDictionary
      guard let face = attrs[kCTFontAttributeName] else { continue }
      let actual = face as! CTFont
      let count = CTRunGetGlyphCount(run)
      var glyphs = [CGGlyph](repeating: 0, count: count)
      var points = [CGPoint](repeating: .zero, count: count)
      CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
      CTRunGetPositions(run, CFRange(location: 0, length: 0), &points)
      for j in glyphs.indices {
        var unit = CGAffineTransform(scaleX: 1 / Self.em, y: 1 / Self.em)
        unit.ty = points[j].y / Self.em
        guard let path = CTFontCreatePathForGlyph(actual, glyphs[j], &unit), !path.isEmpty else {
          continue
        }
        let x = points[j].x / Self.em
        ink = ink.union(path.boundingBoxOfPath.offsetBy(dx: x, dy: 0))
        outlines.append(Outline(path: path, x: x))
      }
    }
    guard !outlines.isEmpty, ink.width > 0, ink.height > 0 else { return nil }
    return Word(marks: outlines, rect: ink, scale: scale)
  }

  // Typeset a block as a whole. Line breaks keep reading order and avoid orphaned
  // articles. Every position is derived from real curves rather than character counts.
  func layout() -> [Placement] {
    guard min(extent.width, extent.height) > 0 else { return [] }
    let language = plan.han ? script : NLLanguage.english
    let breaks = wordStarts(language)
    // Emphasise a whole short compound. An enlarged lone character inside a
    // two-character idea breaks the eye's path across the line.
    var emphasis = plan.feature..<(plan.feature + 1)
    if plan.han && !breaks.isEmpty {
      let starts = plan.tokens.indices.filter { breaks.contains(plan.tokens[$0].offset) }
      if let first = starts.last(where: { $0 <= plan.feature }) {
        let end = starts.first(where: { $0 > plan.feature }) ?? plan.tokens.count
        if end - first <= 3
          && plan.tokens[first..<end].allSatisfy({ $0.text.first?.isLetter == true && !$0.backing })
        {
          emphasis = first..<end
        }
      }
    }
    var words = plan.tokens.enumerated().compactMap {
      shape($1, $0, language, emphasized: emphasis)
    }
    func separator(_ i: Int) -> Int {
      guard i > 0, i < plan.tokens.count else { return 0 }
      let prev = plan.tokens[i - 1]
      return max(0, plan.tokens[i].offset - prev.offset - prev.text.count)
    }
    func breakCost(_ i: Int) -> Double {
      guard i > 0, i < plan.tokens.count else { return 0 }
      let next = plan.tokens[i]
      let prior = plan.tokens[i - 1]
      if prior.backing != next.backing { return -5.8 }
      if prior.backing && next.backing { return 6 }
      guard plan.han else {
        if prior.text.hasSuffix("-") { return 7 }
        if let a = prior.end, let b = next.start, b - a >= 175_000 { return -3.6 }
        return 0
      }
      if next.text.first?.isPunctuation == true { return 20 }
      if separator(i) > 0 { return -7 }
      if plan.tokens[i - 1].text.last?.isPunctuation == true { return -3 }
      return breaks.contains(next.offset) ? 0 : 6
    }
    let count = words.count
    guard count > 0, count == plan.tokens.count else { return [] }
    let unit = min(extent.width, extent.height)
    let w = extent.width / unit
    let h = extent.height / unit
    let vertical =
      plan.han && !plan.rapid && count <= (portrait ? 14 : 6)
      && (arrangement == .column || edition == .fan || edition == .lotus
        || section == .bridge || portrait && arrangement != .line || treatment == 1
        || treatment == 5)
    let gap = plan.han ? 0.23 : plan.rapid ? 0.325 : 0.39
    func space(after i: Int) -> Double {
      let token = plan.tokens[i]
      if token.text.hasSuffix("-") { return 0.055 }
      if plan.han && separator(i + 1) > 0 { return 0.54 }
      if !plan.han && i + 1 < count && token.offset + token.text.count == plan.tokens[i + 1].offset
      {
        return 0.12
      }
      return gap
    }
    let sizeFactor = (large ? 1.1 : 1.0) * (mode == .world ? 0.98 : 1)
    var positions = [CGPoint](repeating: .zero, count: count)
    var rowsForMotion: [Range<Int>] = []
    if vertical {
      let half = count / 2
      let choices = max(1, half - 2)...max(1, min(count - 1, half + 2))
      func penalty(_ i: Int) -> Double { Double(abs(count - 2 * i)) * 0.7 + breakCost(i) }
      let split =
        count <= (portrait ? 6 : 4) ? count : choices.min { penalty($0) < penalty($1) } ?? half
      rowsForMotion = split < count ? [0..<split, split..<count] : [0..<count]
      for i in words.indices {
        let column = i < split ? 0 : 1
        let row = column == 0 ? i : i - split
        let word = words[i]
        let x = (count > split ? (0.5 - Double(column)) * (reprise ? 1.97 : 1.62) : 0)
        let breaksAbove = (i - row...i).filter { $0 > i - row && separator($0) > 0 }.count
        let y =
          Double(row) * 1.405 + Double(column) * (reprise ? 0.85 : 0.40) + Double(breaksAbove)
          * 0.29
        positions[i] = CGPoint(
          x: x - word.rect.midX * word.scale, y: y + word.rect.midY * word.scale)
      }
    } else {
      func width(_ range: Range<Int>) -> Double {
        range.reduce(0) {
          $0 + words[$1].width + ($1 + 1 < range.upperBound ? space(after: $1) : 0)
        }
      }
      var rows = 1
      let length = width(0..<count)
      let single =
        !portrait
        && (length < 12 && arrangement == .line || plan.hook && length < 10 && treatment % 2 == 1)
      if !single && count > 1 {
        if portrait {
          rows = min(count, length > 11.5 ? 3 : length > 4.8 ? 2 : 1)
        } else if count > 2
          && (length > 18 || (arrangement == .column || arrangement == .stack) && length > 10)
        {
          rows = 3
        } else if length > 9
          || ((treatment == 1 || treatment == 3 || plan.hook || arrangement != .line) && count >= 3
            && length > 5.5)
        {
          rows = 2
        }
      }
      if openSky && !portrait && count >= 5 && length > 6.4 {
        rows = length > 16.9 || count >= 13 ? 3 : 2
      }
      if plan.han { rows = count > (portrait ? 5 : 8) ? (count > 16 ? 3 : 2) : 1 }
      if !plan.rapid, !plan.han, plan.tokens.contains(where: \.backing) {
        rows = max(rows, 2)
        // Give a trailing response a separate line under a longer lead.
        if let first = plan.tokens.firstIndex(where: \.backing), first >= 3,
          width(0..<first) > (portrait ? 6.7 : 11.5)
        {
          rows = 3
        }
      }
      if plan.rapid && !portrait { rows = length > 15 ? 2 : 1 }
      if rows == 1 && count > 1 && !plan.han && words[plan.feature].scale > 1.6 {
        words[plan.feature].scale = 1.52
      }
      let attachedWords: Set<String> = [
        "a", "the", "to", "of", "an", "your", "my", "in", "at", "our", "that", "from",
        "for", "and", "with", "between", "beneath", "into", "under", "without", "on",
        "dari", "untuk", "yang", "di", "ke", "dalam", "dan", "demi",
      ]
      let standalone = plan.tokens.map { attachedWords.contains($0.text.lowercased()) }
      if rows == count && count > 2 && standalone.contains(true) { rows -= 1 }
      // Solve all rows together. Greedy wrapping can make the first line
      // perfect and leave half a Chinese phrase orphaned in the last line.
      rows = max(1, min(rows, count))
      let goal = length / Double(rows)
      var sum = [0.0]
      for i in words.indices { sum.append(sum[i] + words[i].width + space(after: i)) }
      var costs = Array(
        repeating: Array(repeating: Double.infinity, count: count + 1), count: rows + 1)
      var parent = Array(repeating: Array(repeating: 0, count: count + 1), count: rows + 1)
      costs[0][0] = 0
      for row in 1...rows {
        for end in row...(count - rows + row) {
          let boundary = end == count ? 0 : breakCost(end)
          for start in row - 1..<end where costs[row - 1][start].isFinite {
            let width = sum[end] - sum[start] - space(after: end - 1)
            let delta = (width - goal) / max(1, goal)
            var cost = costs[row - 1][start] + delta * delta * 12 + boundary
            if end == start + 1 && standalone[start] { cost += 8 }
            if end < count {
              if !plan.han && words[end - 1].width < 0.86 { cost += 1.75 }
              if cadence {
                let right = plan.tokens[end].text.lowercased()
                if standalone[end - 1] {
                  cost += 2.6
                }
                if [
                  "when", "where", "but", "if", "and", "that", "while", "because", "through",
                  "saat", "kalau", "jika", "namun", "tapi", "ketika", "dan",
                ]
                .contains(right) {
                  cost -= 1.32
                }
              }
              if !plan.han && plan.tokens[end - 1].text.last?.isPunctuation == true { cost -= 1.22 }
              if separator(end) > 1 { cost -= 2 }
              if !plan.rapid && !plan.han && (end == plan.feature || end == plan.feature + 1) {
                cost -= 0.65
              }
            }
            if width < goal * 0.38 { cost += 4.8 }
            if cost < costs[row][end] {
              costs[row][end] = cost
              parent[row][end] = start
            }
          }
        }
      }
      var groups = [Range<Int>]()
      var stop = count
      for row in (1...rows).reversed() {
        let start = parent[row][stop]
        groups.insert(start..<stop, at: 0)
        stop = start
      }
      rowsForMotion = groups
      var y = 0.0
      let widest = groups.map(width).max() ?? 1
      for (line, range) in groups.enumerated() {
        let rowWidth = width(range)
        let ascent = range.map { words[$0].rect.maxY * words[$0].scale }.max() ?? 1
        let descent = range.map { -words[$0].rect.minY * words[$0].scale }.max() ?? 0
        let step = Double(line) - Double(groups.count - 1) * 0.5
        var x = -rowWidth / 2
        if !plan.rapid && groups.count > 1 {
          switch arrangement {
          case .left: x = -widest / 2
          case .right: x = widest / 2 - rowWidth
          case .column: x = -widest / 2 + Double(line) * (featured ? 0.64 : 0.16)
          case .verse: x += step * widest * (portrait ? 0.055 : 0.13)
          case .stack, .line: break
          }
        }
        if !portrait && !plan.rapid && groups.count > 1 && !plan.han {
          let sign = plan.variation % 2 == 0 ? 1.0 : -1.0
          if treatment == 0 || treatment == 4 {
            x = -rowWidth / 2 + step * widest * 0.19
          } else if treatment == 1 || treatment == 3 {
            x = -rowWidth / 2 + step * (widest - rowWidth) * sign * 0.79
          }
        }
        if openSky && !portrait && !plan.rapid {
          let direction = (plan.variation + place) % 2 == 0 ? 1.0 : -1.0
          let stride = min(1.62, widest * (treatment == 0 ? 0.08 : 0.18))
          x = -rowWidth * 0.5 + direction * step * stride
        }
        if !portrait && plan.tokens[range].allSatisfy(\.backing) {
          // An answering vocal sits just inside the lead's right edge.
          x = -rowWidth / 2 + max(0, widest - rowWidth) * 0.33
        }
        for i in range {
          let word = words[i]
          positions[i] = CGPoint(x: x - word.rect.minX * word.scale, y: y + ascent)
          x += word.width + space(after: i)
        }
        // A larger lower-case ascender still needs room for its rise and
        // for the descenders directly above it at peak projection.
        let leading = featured ? (portrait ? 0.62 : 0.515) : plan.rapid ? 0.32 : 0.39
        y += ascent + descent + leading
      }
    }
    var bounds = CGRect.null
    for (index, word) in words.enumerated() {
      let p = positions[index]
      bounds = bounds.union(
        CGRect(
          x: p.x + word.rect.minX * word.scale, y: p.y - word.rect.maxY * word.scale,
          width: word.width, height: word.height))
    }
    let region = field
    let roomW = w * min(region.width, 2 * (min(region.cx, 1 - region.cx) - 0.086))
    // The piano lid rises into the lower right of Velvet Theatre. Leave
    // clearance for the extra height of a lifted word at the end of a cue.
    let theatre = scene && place == 20
    let generous = theatre ? 0.483 : (edition == .fan && !portrait ? 0.485 : 0.55)
    let roomH =
      h * (controls ? (portrait ? 0.36 : 0.404) : (openSky ? (plan.han ? 0.51 : 0.488) : generous))
    let desired =
      portrait
      ? 0.211
      : reprise
        ? 0.302
        : featured ? 0.256 : section == .bridge || section == .outro ? 0.146 : serif ? 0.211 : 0.177
    let size = min(roomW / bounds.width, roomH / bounds.height, desired * sizeFactor)
    let margin = max(0, (roomW - bounds.width * size) / 2)
    let align =
      portrait || (mode == .world && !openSky)
      ? 0.0 : arrangement == .left ? -0.62 : arrangement == .right ? 0.62 : 0
    let slack = max(0, 0.414 * w - bounds.width * size / 2)
    let offset = min(slack, max(-slack, (region.cx - 0.5) * w + margin * align))
    let cy = max(controls ? 0.255 : 0.11, region.cy - (controls && mode != .world ? 0.022 : 0))
    let half = bounds.height * size / (2 * h)
    let upper = (controls ? 0.21 : 0.134) + half
    let lower = (controls ? 0.70 : 0.866) - half
    let top = (min(lower, max(cy, upper)) - 0.5) * h
    let total = words.reduce(0) { $0 + $1.marks.count }
    // Every row shares a physical pivot and an interval on the song clock.
    // Group neighbouring tokens, including a column of ideographs. Never
    // replace lyric timings. Untimed rows borrow a weighted reading rhythm.
    var phrasing = [V](repeating: V(0, 0, 0, 1), count: count)
    if !plan.rapid {
      var weights = [0.0]
      for token in plan.tokens {
        let breath = token.text.last?.isPunctuation == true ? 0.48 : 0.0
        weights.append(weights.last! + 0.56 + sqrt(Double(token.text.count)) * 0.49 + breath)
      }
      func boundary(_ i: Int) -> Double {
        if i == 0 { return 0 }
        if i >= count { return 1 }
        if let t = plan.tokens[i].start, let prior = plan.tokens[i - 1].start, t > prior {
          return min(1, max(0, Double(t - cue.start) / Double(max(1, cue.end - cue.start))))
        }
        return weights[i] / weights[count]
      }
      for range in rowsForMotion {
        var line = CGRect.null
        for i in range {
          let j = words[i]
          let x = positions[i].x + j.rect.minX * j.scale
          let y = positions[i].y - j.rect.maxY * j.scale
          line = line.union(CGRect(x: x, y: y, width: j.width, height: j.height))
        }
        let cx = (line.midX - bounds.midX) * size + offset
        let cy = (line.midY - bounds.midY) * size + top
        let interval = V(
          Float(cx), Float(cy), Float(boundary(range.lowerBound)), Float(boundary(range.upperBound))
        )
        for i in range { phrasing[i] = interval }
      }
    }
    var placed = [Placement]()
    for (j, word) in words.enumerated() {
      let p = positions[j]
      let s = size * word.scale
      let x = (p.x - bounds.midX) * size + offset
      let y = (p.y - bounds.midY) * size + top
      let token = plan.tokens[j]
      let a = token.start.map { Double($0 - cue.start) / 1e6 } ?? -1
      let b = token.end.map { Double($0 - cue.start) / 1e6 } ?? -1
      for mark in word.marks {
        let u = Double(placed.count) / Double(max(1, total - 1))
        let rank = count == 1 ? u : Double(j) / Double(max(1, count - 1))
        let flags: Double =
          emphasis.contains(j) ? 1 : j < plan.sharedPrefix ? -1 : 0
        placed.append(
          Placement(
            path: mark.path, x: x + mark.x * s, y: y, scale: s,
            rhythm: V(Float(u), Float(rank), Float(flags), Float(plan.variation % 29)),
            pivot: V(
              Float(x + word.rect.midX * s), Float(y - word.rect.midY * s), Float(a), Float(b)),
            phrase: phrasing[j]))
      }
    }
    return placed
  }
}

// Cache a tightly packed, single-channel atlas for the phrase. The same outlines
// supply a second buffer of ink coordinates. Nothing is read back from the GPU.
@MainActor struct PrintedPhrase {
  let plan: Choreography
  let atlas: MTLTexture
  let letters: MTLBuffer
  let dust: MTLBuffer
  let focus: SIMD4<Float>
  let anchors: SIMD4<Float>
  let stacked: Bool
  let coverage: Float
  let count: Int
  static let points = 16384

  init?(_ typesetter: Typesetter, device: MTLDevice) {
    plan = typesetter.plan
    let ink = typesetter.layout()
    guard !ink.isEmpty else { return nil }
    // Attach the moving light to the actual words, including vertical
    // right-to-left columns. Positions are in units of the shorter edge.
    let first = ink.prefix { $0.rhythm.y == ink[0].rhythm.y }.reduce(CGRect.null) {
      $0.union($1.rect)
    }
    let last = ink.reversed().prefix { $0.rhythm.y == ink.last!.rhythm.y }.reduce(CGRect.null) {
      $0.union($1.rect)
    }
    anchors = SIMD4(Float(first.midX), Float(first.maxY), Float(last.midX), Float(last.maxY))
    let emphasis = ink.filter { $0.rhythm.z > 0 }.reduce(CGRect.null) { $0.union($1.rect) }
    let block = ink.reduce(CGRect.null) { $0.union($1.rect) }
    let key = emphasis.isNull ? block : emphasis
    // All strokes use the same distances, in the same units as rect. A full
    // line has less freedom to travel than a single word in the same frame.
    let extent = typesetter.extent
    let unit = min(extent.width, extent.height)
    let w = extent.width / unit
    let h = extent.height / unit
    let x = 0.425 * w
    let y = (typesetter.controls ? 0.342 : 0.41) * h
    let floor = (typesetter.controls ? 0.24 : 0.41) * h
    let clearance = SIMD4<Float>(
      Float(x + block.minX), Float(y + block.minY),
      Float(x - block.maxX), Float(floor - block.maxY))
    let lineHeight = ink.map(\.scale).min() ?? 0.12
    stacked = block.height > 1.63 * lineHeight
    focus = SIMD4(Float(key.midX), Float(key.midY), Float(key.width), Float(lineHeight))
    var density = 1450.0
    var frames = [CGRect]()
    let side = 2048
    var height = 0
    let pad = 6
    while density >= 180 {
      frames = []
      var x = 0
      var y = 0
      var row = 0
      for piece in ink {
        let box = piece.rect
        let w = Int(ceil(box.width * density)) + 2 * pad
        let h = Int(ceil(box.height * density)) + 2 * pad
        if w > side { break }
        if x + w > side {
          x = 0
          y += row
          row = 0
        }
        if y + h > side { break }
        frames.append(CGRect(x: x, y: y, width: w, height: h))
        x += w
        row = max(row, h)
      }
      height = y + row
      if frames.count == ink.count { break }
      density *= 0.74
    }
    guard frames.count == ink.count, height > 0,
      let ctx = CGContext(
        data: nil, width: side, height: height, bitsPerComponent: 8, bytesPerRow: side,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    ctx.setFillColor(gray: 1, alpha: 1)
    var specs = [Letter]()
    for (mark, frame) in zip(ink, frames) {
      let r = mark.rect
      let u = frame.minX + Double(pad)
      let v = frame.minY + Double(pad)
      ctx.saveGState()
      ctx.translateBy(
        x: u + (mark.x - r.minX) * density, y: Double(height) - v + (r.minY - mark.y) * density)
      ctx.scaleBy(x: mark.scale * density, y: mark.scale * density)
      ctx.addPath(mark.path)
      ctx.fillPath()
      ctx.restoreGState()
      let back = Double(pad) / density
      let width = frame.width / density
      let h = frame.height / density
      let rect = SIMD4<Float>(
        Float(r.minX - back + width / 2), Float(r.minY - back + h / 2), Float(width), Float(h))
      let uv = SIMD4<Float>(
        Float(frame.minX) / Float(side), Float(frame.minY) / Float(height),
        Float(frame.width) / Float(side), Float(frame.height) / Float(height))
      specs.append(
        Letter(
          rect: rect, atlas: uv, rhythm: mark.rhythm, pivot: mark.pivot, clearance: clearance,
          phrase: mark.phrase))
    }
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: side, height: height, mipmapped: false)
    desc.usage = .shaderRead
    guard let surface = device.makeTexture(descriptor: desc), let raw = ctx.data else { return nil }
    surface.replace(
      region: MTLRegionMake2D(0, 0, side, height), mipmapLevel: 0, withBytes: raw, bytesPerRow: side
    )
    let pixels = raw.assumingMemoryBound(to: UInt8.self)
    var samples = [SIMD4<Float>]()
    samples.reserveCapacity(50000)
    for (letter, frame) in zip(specs, frames) {
      let w = Int(frame.width)
      let h = Int(frame.height)
      let origin = Int(frame.minY) * side + Int(frame.minX)
      let step = max(1, Int(density / 625))
      for row in stride(from: pad, to: h - pad, by: step) {
        for col in stride(from: pad, to: w - pad, by: step) {
          if pixels[origin + row * side + col] < 100 { continue }
          let x = letter.rect.x + Float(col - w / 2) / Float(density)
          let y = letter.rect.y + Float(row - h / 2) / Float(density)
          samples.append(SIMD4(x, y, letter.rhythm.x, letter.rhythm.z))
        }
      }
    }
    guard !samples.isEmpty else { return nil }
    // Reuse the already sampled silhouette. A dense white page can be much
    // brighter than a single fine word of the same color in a dark room.
    let pitch = Double(max(1, Int(density / 625))) / density
    coverage = Float(min(1, Double(samples.count) * pitch * pitch / (w * h)))
    // Stratified correspondence keeps adjacent sparks on related trajectories.
    var points = [SIMD4<Float>]()
    points.reserveCapacity(Self.points)
    for i in 0..<Self.points {
      let index = (i * samples.count) / Self.points
      let t = (i * 47 + 31) % 127
      points.append(samples[min(samples.count - 1, index + t - 63 < 0 ? index : index + t - 63)])
    }
    guard
      let nodes = device.makeBuffer(
        bytes: specs, length: MemoryLayout<Letter>.stride * specs.count, options: .storageModeShared
      ),
      let cloud = device.makeBuffer(
        bytes: points, length: MemoryLayout<SIMD4<Float>>.stride * points.count,
        options: .storageModeShared)
    else { return nil }
    atlas = surface
    letters = nodes
    dust = cloud
    count = specs.count
  }
}
