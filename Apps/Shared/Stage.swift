import AksaraKit
import SwiftUI

let ink = Color(red: 0.963, green: 0.967, blue: 0.945)
let paper = Color(red: 0.015, green: 0.023, blue: 0.032)
func uptime() -> Micros { Micros(ProcessInfo.processInfo.systemUptime * 1_000_000) }

struct Stage: View {
  var score: Score?
  let time: Micros
  var still = false
  var larger = false
  var design: StageDesign?
  var controls = false
  var settled = false
  var overrideMode: RoomMode?
  @AppStorage("roomMode") private var room: RoomMode = .gallery
  private var mode: RoomMode { overrideMode ?? room }
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var failedCue: String?
  @State private var rendererReady = LetterView.available

  private struct World: Hashable {
    let edition: Edition
    let seed: Int
    let hues: [Int]
  }
  private func intensity(_ cue: Cue, line: SongReading.Line) -> Double {
    let motion = LyricMotion(cue: cue, at: time)
    // Blend the line envelope with actual word attacks only where timestamps exist.
    let wave = sin(.pi * motion.fraction)
    let pulse =
      cue.spans.first(where: { $0.start <= time && $0.end > time }).map {
        sin(.pi * Double(time - $0.start) / Double(max(1, $0.end - $0.start)))
      } ?? 0
    let duration = Double(cue.end - cue.start) / 1e6
    let strength = 0.34 + line.intensity * 0.41 + (line.opening ? 0.10 : 0) + pulse * 0.15
    return wave * wave * strength * min(1, duration / 2.2)
  }

  var body: some View {
    let active = score?.indices(at: time) ?? []
    let selection = design ?? StageDesign(seed: Int(score?.seed ?? 0))
    let style = mode == .world ? selection.forWorld() : selection
    let frozen = still || reduce
    let pigment = StageColors(style: style)
    // A pinned scene can still change color when a new cover arrives.
    let world = World(edition: style.edition, seed: style.seed, hues: style.hues)
    let arc = frozen ? Journey.Frame.neutral : score?.journey.frame(at: time) ?? .neutral
    let inks = mode == .midnight ? pigment.warmed() : pigment
    let energy =
      active.first.flatMap { i in score.map { intensity($0.cues[i], line: $0.reading.lines[i]) } }
      ?? 0
    GeometryReader { box in
      let multi = active.count > 1
      let art =
        (!frozen || mode == .world) && rendererReady && StageGPU.available && score != nil
      let kinetic =
        art && !multi
        && active.first.map { index in
          score.map { failedCue != $0.cues[index].text && Choreography.eligible($0.cues[index]) }
            ?? false
        } != false
      let phase = frozen ? 0 : Double(time) / 1e6
      ZStack {
        paper
        let inside = mode == .world && art
        if !inside {
          StageWorld(
            design: style, time: phase, inks: pigment, pulse: frozen ? 0 : energy, arc: arc,
            mode: mode, still: frozen
          )
          .id(world).transition(.opacity)
          .animation(frozen ? nil : .easeInOut(duration: 1.25), value: mode)
          if art {
            let quiet = mode == .gallery ? 0.24 : 0.46
            let ground = inks.daylight ? pigment.ground : paper
            ground.opacity(quiet - arc.light * 0.12).allowsHitTesting(false)
            RadialGradient(
              colors: [ground.opacity(0.49), ground.opacity(0.21), .clear], center: .center,
              startRadius: 20, endRadius: box.size.width * 0.68
            )
            .allowsHitTesting(false)
          }
          FilmGrain()
        }
        if controls && !inside {
          LinearGradient(
            stops: [
              .init(color: paper.opacity(0.84), location: 0),
              .init(color: .clear, location: 0.31), .init(color: .clear, location: 0.65),
              .init(color: paper.opacity(0.89), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        if let score, kinetic || inside {
          KineticType(
            score: score, active: kinetic ? active.first : nil, time: time, style: style,
            colors: inks, mode: mode,
            controls: controls, large: larger, settled: settled || frozen,
            still: frozen,
            world: style.pair.world,
            failedCue: $failedCue
          )
          .frame(width: box.size.width, height: box.size.height)
          .allowsHitTesting(false)
          .accessibilityElement(children: .ignore)
          .accessibilityHidden(!kinetic)
          .accessibilityLabel(active.first.map { score.cues[$0].text } ?? "")
          .accessibilityIdentifier("kinetic-ink")
          .accessibilityValue(
            [style.pair.title, style.analysis?.source].compactMap { $0 }.joined(separator: " · ")
          )
          .overlay {
            if inside && controls {
              LinearGradient(
                stops: [
                  .init(color: paper.opacity(0.78), location: 0),
                  .init(color: .clear, location: 0.27), .init(color: .clear, location: 0.71),
                  .init(color: paper.opacity(0.86), location: 1),
                ], startPoint: .top, endPoint: .bottom
              ).allowsHitTesting(false)
            }
          }
        }
        if let score, !kinetic {
          if !inside, !multi, !frozen, let i = score.indices(at: time - LyricMotion.trail).last,
            score.cues[i].end <= time,
            active.first.map({ score.cues[$0].end - score.cues[$0].start > 2_350_000 }) ?? true
          {
            voice(score, i, style, inks, box.size, false, false).accessibilityHidden(true)
          }
          if let i = active.first {
            voice(score, i, style, inks, box.size, frozen, multi)
            if multi { voice(score, active[1], style, inks, box.size, frozen, true, second: true) }
          }
        }
        if !frozen && !art {
          NearField(
            t: phase, light: arc.light, power: mode.intensity, seed: style.seed, color: inks.ice,
            group: style.edition.group)
        }
      }
      .clipped()
      .animation(frozen ? nil : .easeInOut(duration: 0.55), value: world)
    }
    .task { if !rendererReady { rendererReady = await LetterView.prepare() } }
  }

  @ViewBuilder private func voice(
    _ score: Score, _ index: Int, _ style: StageDesign, _ colors: StageColors,
    _ canvas: CGSize, _ frozen: Bool, _ multi: Bool, second: Bool = false
  ) -> some View {
    let cue = score.cues[index]
    let line = score.reading.lines[index]
    let clock = LyricMotion(cue: cue, at: time)
    if frozen || clock.release < 1 {
      Phrase(
        cue: cue, line: line, clock: clock, time: time, colors: colors, style: style,
        canvas: canvas,
        magnification: (mode == .gallery ? 0.81 : 1) * (larger ? 1.15 : 1)
          * (multi ? (second ? 0.68 : 0.78) : 1),
        frozen: frozen, multi: multi, controls: controls, role: score.journey.lines[index],
        power: mode.intensity
      )
      .position(x: canvas.width * 0.5, y: canvas.height * (multi ? (second ? 0.61 : 0.355) : 0.48))
    }
  }
}

/// Work in text layout coordinates so shaping and accessibility stay native.
private struct LetterLight: TextRenderer {
  let clock: LyricMotion
  let em, phase, start, range, bend, arc: Double
  let gesture: Int
  let shaped, frozen: Bool
  var displayPadding: EdgeInsets {
    EdgeInsets(top: em * 0.64, leading: em * 0.46, bottom: em * 0.64, trailing: em * 0.46)
  }

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    if frozen || shaped || clock.stagger == 0 {
      if !frozen { context.opacity *= clock.arrival(at: 0) }
      for line in layout { context.draw(line, options: .disablesSubpixelQuantization) }
      return
    }
    let count = layout.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
    var index = 0
    for line in layout {
      for run in line {
        for glyph in run {
          let u = Double(index) / Double(max(1, count - 1))
          let opacity = clock.arrival(at: start + range * u)
          let residual = 1 - opacity
          let release = clock.release * clock.release
          let theta = 3.2 * u + phase
          let wave = sin(theta)
          let travel = residual * 0.29 + release * 0.48
          var x = 0.0
          var y = 0.0
          switch gesture {
          case 0: y = bend * wave + residual * 0.29 - release * 0.48
          case 1: y = bend * 0.36 * wave - travel * (0.92 - 0.44 * u)
          case 2:
            x = travel + 0.06 * cos(phase)
            y = bend * 0.4 * wave
          case 3:
            x = (u - 0.5) * (0.24 * cos(phase) + travel)
            y = bend * 0.29 * wave
          case 4:
            y = (u - 0.5) * bend * cos(phase)
            x = (0.5 - u) * travel
          default: y = (bend + 0.09) * wave + travel * wave
          }
          var copy = context
          copy.opacity *= opacity
          copy.translateBy(x: x * em, y: y * em)
          if arc != 0 && count > 3 {
            // Wrap the baseline around the scene's disc. Use physical glyph positions
            // so narrow and wide letters follow the same tangent.
            let bounds = glyph.typographicBounds.rect
            let row = line.typographicBounds.rect
            let dx = (bounds.midX - row.midX) / max(row.width, 1)
            let slope = arc * (0.85 + 0.15 * cos(phase))
            let lift = slope * (dx * dx - 0.115) * row.width
            copy.translateBy(x: bounds.midX, y: bounds.midY + lift)
            copy.rotate(by: .radians(atan(2 * dx * slope)))
            copy.translateBy(x: -bounds.midX, y: -bounds.midY)
          }
          copy.draw(glyph, options: .disablesSubpixelQuantization)
          index += 1
        }
      }
    }
  }
}

private struct Phrase: View {
  let cue: Cue
  let line: SongReading.Line
  let clock: LyricMotion
  let time: Micros
  let colors: StageColors
  let style: StageDesign
  let canvas: CGSize
  let magnification: Double
  let frozen, multi, controls: Bool
  let role: Journey.Section
  let power: Double
  private var signature: Int { (style.seed + edition.rawValue + cue.phrasing.shape) % 7 }
  private var reprise: Bool { role == .chorus && cue.occurrence > 1 }
  private var sweeping: Bool {
    power > 0.8 && !frozen && !multi && !portrait && !controls && role == .chorus
      && cue.text.count <= 16
      && cue.phrasing.individualLetters && cue.spans.isEmpty && clock.stagger > 0
  }
  private var panoramic: Bool {
    role == .bridge || role == .lift || role == .outro || signature == 3 || signature == 6
      || (role == .intro && signature % 2 == 0)
  }
  private var slender: Bool { role == .bridge || role == .outro || role == .intro }
  private var portrait: Bool { canvas.width < canvas.height }
  private var unit: Double { min(canvas.width, canvas.height) * magnification }
  private var edition: Edition { style.edition }
  private var variation: Int { style.seed + cue.phrasing.shape + edition.rawValue }
  private var flowing: Bool { !frozen && clock.stagger > 0 }
  private var phase: Double {
    frozen
      ? 0
      : Double(time) / 1e6 * (0.28 + style.pace * 0.41) * (0.52 + 0.48 * power)
        + Double(variation % 19)
  }
  private var release: Double { frozen ? 0 : clock.release }
  private var gesture: Int {
    switch line.mood {
    case .flight: 0
    case .water: 1
    case .city: 2
    case .force: 3
    case .quiet, .longing: 4
    case .night, .earth, .warmth: 5
    case nil: (style.direction.geometry + edition.rawValue + cue.occurrence) % 6
    }
  }
  private var layout: Composition {
    if multi || sweeping { return .line }
    if role == .bridge { return cue.phrasing.han ? .column : .verse }
    if role == .lift { return .stack }
    if role == .chorus && signature % 2 == 0 { return .stack }
    if role == .outro { return .line }
    if line.refrain && cue.occurrence > 1 && cue.occurrence % 2 == 0 { return .stack }
    return edition.plate.layout
  }
  private var side: Double {
    if portrait { return 0 }
    switch layout {
    case .column, .left: return -1
    case .right: return 1
    default: return 0
    }
  }
  private var width: Double {
    canvas.width * (portrait ? 0.83 : side == 0 ? 0.8 : 0.53)
  }
  private var pen: Int {
    if role == .chorus { return signature % 3 == 0 ? 1 : 2 }
    if slender { return signature % 2 == 0 ? 1 : 0 }
    if line.refrain { return 2 }
    if line.opening && layout == .verse { return 1 }
    switch edition {
    case .birds, .blind, .sea, .bloom, .lotus, .branch, .balance, .cloud, .snow, .print, .arcade,
      .rain,
      .mountain, .rosette, .twin, .phases, .frond, .tide:
      return 1
    case .collage, .dots, .vinyl, .tower, .tiles, .scan, .solstice, .fire, .prism, .sound, .hall:
      return 2
    case .seeds, .glass, .jelly, .bokeh, .folds: return 3
    default: return 0
    }
  }
  private func face(_ size: Double, strong: Bool) -> Font {
    let accent = strong || line.refrain || role == .chorus
    switch pen {
    case 1:
      let base = Font.system(size: size, weight: accent ? .semibold : .regular, design: .serif)
      return strong && !cue.phrasing.han && edition.rawValue % 2 == 0 ? base.italic() : base
    case 2: return displayFace(size, accent ? 780 : 540)
    case 3: return .system(size: size, weight: accent ? .semibold : .regular, design: .rounded)
    default:
      let weight = Int(line.intensity * 136) + style.direction.type * 23
      return displayFace(size, (strong ? 491 : 348) + weight)
    }
  }
  private var shadow: Color { colors.daylight ? .white.opacity(0.62) : .black.opacity(0.89) }

  private var arc: Double {
    switch edition {
    case .fan, .vinyl, .rosette, .phases: 0.32
    case .saturn, .sands, .twin, .knots: -0.24
    case .mountain, .tide, .forest, .cloud: 0.17
    case .birds, .aurora, .contours, .silk: -0.15
    default: 0
    }
  }

  private var rise: Double {
    if multi || vertical || sweeping || controls && cue.text.count > 28 { return 0 }
    let distance: Double =
      switch edition {
      case .phases, .grid, .mountain, .forest, .skyline, .tide, .stairs: -0.125
      case .saturn, .tower, .branch, .bloom, .aurora, .cloud, .meteor: 0.085
      case .solstice, .sea, .snow, .fire: -0.046
      default: 0
      }
    let stagePosition =
      role == .bridge ? 0.06 : role == .lift ? -0.055 : role == .outro ? 0.049 : distance
    return stagePosition * (controls ? 0.42 : 1) * (portrait ? 0.64 : 1)
  }

  private func setting(
    _ text: Text, em: Double, strong: Bool, start: Double = 0, range: Double = 1,
    lines: Int = 1, shaped: Bool = false, measure: Double? = nil
  ) -> some View {
    let p = phase + start * 3
    let sweep = flowing ? 0.5 + 0.5 * sin(p * 0.91) : 0.5
    let spacing =
      cue.phrasing.han
      ? 0.083 : !cue.phrasing.individualLetters ? 0 : strong ? -0.021 : pen == 0 ? 0.034 : 0
    let arrival =
      flowing && clock.elapsed + clock.remaining > 3.25 ? 1 - clock.arrival(at: start) : 0
    let bend = lines > 1 ? 0.028 : gesture == 1 || gesture == 5 ? 0.087 : 0.044
    let limit = measure ?? width
    return text.font(face(em, strong: strong))
      .tracking(em * (slender && lines == 1 && cue.phrasing.individualLetters ? 0.084 : spacing))
      .lineSpacing(em * 0.047)
      .foregroundStyle(colors.paint(sweep))
      .multilineTextAlignment(.center)
      .lineLimit(lines).minimumScaleFactor(0.10)
      .textRenderer(
        LetterLight(
          clock: clock, em: em, phase: p, start: start, range: range, bend: bend,
          arc: lines == 1 ? (sweeping ? (reprise ? -0.22 : 0.19) : arc) : 0, gesture: gesture,
          shaped: shaped, frozen: frozen)
      )
      // Measure the full glyph run before applying transforms. Some TextRenderer
      // runs use unscaled glyph positions after minimumScaleFactor has fitted the box.
      .fixedSize(horizontal: lines == 1, vertical: lines == 1)
      .visualEffect { content, proxy in
        content.scaleEffect(lines == 1 ? min(1, limit / max(1, proxy.size.width)) : 1)
      }
      .blur(radius: arrival * min(em * 0.09, 12))
      .shadow(color: shadow, radius: em * 0.09, y: em * 0.026)
  }

  private var words: Text {
    if cue.spans.isEmpty {
      let value = portrait || side != 0 ? cue.phrasing.narrow : cue.phrasing.wide
      return Text(verbatim: value)
    }
    var text = AttributedString()
    for span in cue.spans {
      var segment = AttributedString(span.text)
      let active = time >= span.start && time < span.end
      // Changing font weight here refits the entire line when a word ends.
      // Leave weight to the phrase and highlight timed spans with light.
      segment.foregroundColor =
        active ? colors.glint : colors.pearl.opacity(time >= span.end ? 0.92 : 0.68)
      text.append(segment)
    }
    return Text(text)
  }

  private func part(_ value: String, strong: Bool, second: Bool) -> some View {
    let a = second ? 1.0 : -1.0
    let drift = flowing ? 0.027 * sin(phase + a) : 0
    let em = unit * (strong ? (line.refrain ? 0.216 : 0.194) : 0.091)
    let offset = (strong ? 0.064 : 0.136) + abs(arc) * 0.055
    let staggered = [.window, .tower, .stairs, .collage, .tiles, .scan, .skyline, .print].contains(
      edition)
    let alignment: Alignment = !staggered && side < 0 ? .leading : .center
    let push =
      staggered
      ? width * a * (portrait ? 0.079 : 0.122)
      : (side == 0 ? unit * a * (portrait ? 0.023 : 0.084) : 0)
    let measure = width * (staggered ? 0.71 : side == 0 ? 0.86 : 0.96)
    return setting(
      Text(verbatim: value), em: em, strong: strong, start: second ? 0.42 : 0,
      range: second ? 0.58 : 0.42, measure: measure
    )
    .frame(width: measure, height: em * 1.32, alignment: alignment)
    .scaleEffect(1 + drift * a)
    .offset(x: push + unit * drift, y: unit * (a * offset + 0.28 * drift))
  }

  private var vertical: Bool {
    cue.phrasing.han && !multi && cue.spans.isEmpty
      && (cue.text.count <= 9 || cue.phrasing.hanPause != nil)
      && (layout == .column || (portrait && pen == 1 && cue.text.count < 7))
  }

  private var couplet: Bool {
    cue.phrasing.hanPause != nil
      || (!vertical && cue.text.count >= 6
        && (layout == .stack || (portrait && (layout == .left || layout == .right))
          || cue.text.count > 10))
  }

  /// Fit a short Han phrase as one reading unit. Its semantic accent comes from
  /// the line analysis and travels on the same clock as the underlying scene.
  private var ideographs: some View {
    let pause = cue.phrasing.hanPause
    let n = cue.text.count - (pause?.count ?? 0)
    let limit = vertical ? canvas.height * (controls ? 0.43 : 0.68) : width
    let split = pause?.lowerBound ?? (couplet ? (n + 1) / 2 : n)
    let longest = max(split, n - split)
    let em = min(
      unit * (couplet ? 0.139 : 0.157), limit / (Double(longest) * 1.18 + (couplet ? 1.16 : 0.38)))
    let letters = Array(cue.text)
    return ZStack {
      ForEach(0..<n, id: \.self) { index in
        let source = index < split ? index : index + (pause?.count ?? 0)
        let u = Double(index) / Double(max(1, n - 1))
        let hero = line.accent == source || (line.accent == nil && line.refrain && index == n - 1)
        let wave = flowing ? sin(phase + u * 3.74) : 0
        let amount = frozen ? 1 : clock.arrival(at: u)
        let shift = em * (0.115 * wave + 0.28 * (1 - amount))
        let follow = flowing ? exp(-pow((u - 1.4 * clock.fraction + 0.2) * 4.8, 2)) : 0
        let row = index < split ? -1.0 : 1.0
        let count = index < split ? split : n - split
        let slot = index < split ? index : index - split
        let axis = (Double(slot) - Double(count - 1) / 2) * em * 1.17
        let stagger = couplet ? row * em * 0.44 : 0
        let separation = couplet ? row * em * 0.76 : 0
        let x = vertical ? shift - separation : axis + stagger
        let y = vertical ? axis + stagger : shift + separation
        Text(verbatim: String(letters[source]))
          .font(face(em * (hero ? 1.16 : 1), strong: hero))
          .foregroundStyle(hero ? colors.glint : colors.pearl)
          .scaleEffect(1 + 0.083 * follow)
          .offset(x: x, y: y - 0.054 * em * follow)
          .opacity(amount * (flowing && !hero ? 0.86 + 0.14 * follow : 1))
      }
    }.shadow(color: shadow, radius: em * 0.11, y: em * 0.018)
  }

  @ViewBuilder private var composition: some View {
    if cue.phrasing.han && cue.spans.isEmpty && !multi {
      ideographs
    } else if sweeping {
      setting(
        words, em: unit * (reprise ? 0.292 : 0.237), strong: true,
        measure: canvas.width * (reprise ? 0.79 : 0.74)
      )
      .frame(width: canvas.width * 0.82, height: canvas.height * 0.46)
      .offset(x: -canvas.width * (reprise ? 0.054 : 0.045))
    } else if let pair = cue.phrasing.pair, !multi, !panoramic, cue.spans.isEmpty,
      clock.stagger > 0,
      layout != .line, !(layout == .verse && !line.refrain), cue.text.count <= (portrait ? 27 : 36)
    {
      ZStack {
        part(pair.first, strong: pair.emphasisFirst, second: false)
        part(pair.second, strong: !pair.emphasisFirst, second: true)
      }
    } else {
      let long = cue.text.count > (portrait ? 28 : 45)
      let em =
        unit * (long ? 0.085 : cue.text.count < 10 ? 0.181 : 0.118)
        * (role == .bridge ? 0.76 : role == .lift ? 1.18 : 1)
      let single =
        (layout == .line || panoramic) && !portrait && cue.text.count <= 22 && !multi
        && !cue.phrasing.narrow.contains("\n")
      let lines = single ? 1 : multi ? 3 : portrait ? 6 : 4
      let joined = !cue.phrasing.individualLetters || !cue.spans.isEmpty || long
      setting(
        words, em: em, strong: line.refrain || line.intensity > 0.71, lines: lines, shaped: joined
      )
      .frame(
        width: width, height: canvas.height * (multi ? 0.2 : 0.445),
        alignment: side < 0 ? .leading : .center)
    }
  }
  var body: some View {
    let sway = flowing ? power * sin(phase * 0.73) : 0
    let exit = flowing ? release * release : 0
    let scale = flowing ? 1 + 0.022 * sway + (gesture == 4 ? -0.15 : 0.13) * release : 1
    let alpha = 1 - release
    let x = side * canvas.width * 0.166 + unit * (0.021 * sway + (gesture == 2 ? 0.28 : 0) * exit)
    let y = canvas.height * rise + unit * (0.016 * sway + (gesture == 1 ? 0.17 : -0.16) * exit)
    let substrate = colors.daylight ? colors.ground : paper
    composition
      .colorEffect(
        ShaderLibrary.aksaraInk(
          .float4(unit, phase, power, colors.daylight ? 0.0 : 1.0), .color(colors.glint)),
        isEnabled: StageGPU.available && flowing
      )
      .background {
        if !controls && !portrait && !multi && cue.text.count <= 27
          && (edition == .sea || edition == .grid)
        {
          composition
            .scaleEffect(x: 1, y: -0.47)
            .distortionEffect(
              ShaderLibrary.aksaraWater(.float(phase), .float(unit / 520)),
              maxSampleOffset: CGSize(width: unit * 0.016, height: unit * 0.006),
              isEnabled: StageGPU.available && flowing
            )
            .blur(radius: unit * 0.005)
            .opacity(0.19)
            .offset(x: unit * 0.018 * sway, y: canvas.height * (edition == .sea ? 0.32 : 0.37))
            .accessibilityHidden(true)
        }
      }
      .background {
        RadialGradient(
          colors: [substrate.opacity(colors.daylight ? 0.67 : 0.64), .clear], center: .center,
          startRadius: width * 0.095, endRadius: width * 0.61
        )
        .frame(width: width * 1.32, height: unit * 1.25)
      }
      .scaleEffect(scale)
      .rotationEffect(.degrees(gesture == 5 && flowing ? 1.45 * sway : 0))
      .offset(x: x, y: y)
      .blur(radius: unit * 0.010 * exit)
      .overlay {
        if sweeping && (reprise || (edition != .sea && edition != .grid)) {
          let motif = cue.text
          Text(verbatim: motif).font(face(unit * 0.45, strong: true)).lineLimit(1)
            .minimumScaleFactor(0.38).foregroundStyle(colors.pearl.opacity(reprise ? 0.11 : 0.077))
            .frame(width: canvas.width * 1.28)
            .offset(x: unit * 0.12 * sway, y: unit * (reprise ? -0.42 : 0.42))
            .opacity(frozen ? 1 : clock.arrival(at: 0)).accessibilityHidden(true)
        }
      }
      .opacity(alpha * alpha * (1 - exit))
      .transaction { $0.animation = nil }
      .accessibilityElement(children: .ignore).accessibilityLabel(cue.text)
  }
}
