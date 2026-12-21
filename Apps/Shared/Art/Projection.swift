import AksaraKit
import Metal
import SwiftUI

enum StageGPU {
  static let available =
    Bundle.main.url(forResource: "default", withExtension: "metallib") != nil
    && MTLCreateSystemDefaultDevice() != nil
}

struct StageWorld: View {
  let design: StageDesign
  let time: Double
  let inks: StageColors
  let pulse: Double
  let arc: Journey.Frame
  let mode: RoomMode
  let still: Bool
  var material: Int {
    switch design.edition {
    case .sea, .tide, .grid, .rain, .lotus, .jelly, .glass, .snow: 0
    case .prism, .lens, .mirror, .bokeh, .tower, .blind, .tiles, .arcade, .window, .hall, .scan,
      .vinyl:
      1
    case .silk, .aurora, .bloom, .dust, .fire, .sands, .frond, .knots, .cloud, .meteor, .print,
      .contours:
      2
    default: 3
    }
  }
  var treatment: Double {
    switch design.edition {
    case .sea: return 1
    case .solstice, .twin, .phases, .saturn, .meteor, .constellation: return 2
    case .silk, .aurora, .contours, .knots, .dust, .fire: return 3
    case .lens, .glass, .prism, .mirror: return 4
    case .mountain, .forest, .skyline, .sands, .birds: return 5
    default: return 0
    }
  }
  var body: some View {
    let power = mode.intensity
    let t = still ? 0 : time * (0.14 + 0.19 * design.pace) * power
    let tilt = still ? 0 : arc.turn
    let amplitude = max(0.48, min(1.08, 0.91 + (design.analysis?.sentiment ?? 0) * 0.44))
    let energy = still ? 0.25 : min(1, (arc.light * 0.82 + pulse * 0.29) * amplitude)
    let scale = still ? 1 : 1 + power * (0.075 + 0.043 * cos(t * 0.36) + 0.06 * (1 - energy))
    let environmentTime = still ? 0 : time * (0.46 + power * 0.54)
    let clock = environmentTime * design.speed + Double(design.seed % 47)
    let horizonLight = design.edition == .sea ? 0.74 + 0.046 * cos(clock * 0.41) : 0.3
    let stage = ChromaticField(
      design: design, time: environmentTime, inks: inks,
      breath: pulse * power, opening: energy)
    GeometryReader { box in
      let w = box.size.width
      let h = box.size.height
      Group {
        if StageGPU.available {
          stage.layerEffect(
            ShaderLibrary.aksaraLight(
              .float2(w, h), .float4(t, energy, tilt, power),
              .float4(
                Double(material), treatment, Double(design.seed % 23),
                horizonLight
              ),
              .color(inks.flame), .color(inks.ice),
              .float4(
                Double(design.edition.rawValue), arc.reprise ? 1 : 0,
                inks.daylight ? 1 : 0, pulse)), maxSampleOffset: CGSize(width: 24, height: 24))
        } else {
          stage
        }
      }
      .scaleEffect(scale, anchor: UnitPoint(x: 0.5 + tilt * 0.26, y: 0.5 + 0.2 * sin(t * 0.48)))
      .rotation3DEffect(
        .degrees(tilt * power * (scale - 1) * 23), axis: (x: 0.21, y: 1, z: 0), perspective: 0.38
      )
      .saturation(0.91 + energy * 0.38)
      .overlay {
        if mode == .midnight {
          Color(red: 0.32, green: 0.14, blue: 0.06).opacity(0.32).blendMode(.multiply)
          Color(red: 0.019, green: 0.014, blue: 0.029).opacity(inks.daylight ? 0.70 : 0.42)
        } else if inks.daylight {
          paper.opacity(mode == .gallery ? 0.12 : 0.075)
        }
      }
    }.clipped().allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// Project a field of motes at different depths across the focal plane.
/// The closest layer passes over the lettering, with lower opacity in the reading area.
struct NearField: View {
  let t, light, power: Double
  let seed: Int
  let color: Color
  let group: Int
  var body: some View {
    Canvas { c, s in
      let m = min(s.width, s.height)
      func hash(_ i: Int) -> Double {
        let v = sin(Double(i * 1297 + seed) * 3.324) * 26157
        return v - floor(v)
      }
      let time = t * power
      for i in 0..<54 {
        let z = hash(i + 147) + time * 0.022
        let u = z - floor(z)
        let depth = 1.7 - 1.23 * u
        let x = (hash(i) - 0.5 + 0.065 * sin(time * 0.21 + Double(i))) / depth
        let y = (hash(i + 62) - 0.5 + 0.11 * cos(time * 0.19 + Double(i))) / depth
        guard abs(x) < 0.63, abs(y) < 0.63 else { continue }
        let soft = abs(depth - 1)
        let r = m * (0.0014 + 0.026 * pow(soft, 3)) / depth
        let p = CGPoint(x: s.width * (0.5 + x), y: s.height * (0.5 + y))
        let a =
          sin(u * Double.pi) * (0.23 + light * 0.44) * power * (abs(x) + abs(y) < 0.38 ? 0.41 : 1)
        let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        c.fill(
          Path(ellipseIn: rect),
          with: .radialGradient(
            Gradient(colors: [color.opacity(a), color.opacity(a * 0.44), .clear]), center: p,
            startRadius: 0, endRadius: r))
      }
      // A veil of light crosses the type on the same clock as the camera.
      let w = s.width
      let h = s.height
      let dx = w * (0.5 + 0.86 * sin(time * 0.109 + Double(seed % 23)))
      let slope = group % 2 == 0 ? h * 0.38 : -h * 0.39
      let a = power * (0.06 + light * 0.14)
      c.fill(
        Path(CGRect(origin: .zero, size: s)),
        with: .linearGradient(
          Gradient(stops: [
            .init(color: .clear, location: 0), .init(color: color.opacity(a), location: 0.53),
            .init(color: color.opacity(a * 0.31), location: 0.55),
            .init(color: .clear, location: 1),
          ]),
          startPoint: CGPoint(x: dx - m * 0.36, y: h / 2),
          endPoint: CGPoint(x: dx + m * 0.36, y: h / 2 + slope)))
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct SingAlong: View {
  let score: Score
  let time: Micros
  let still: Bool
  let large: Bool
  let active: [Int]
  var compact = false
  var body: some View {
    GeometryReader { box in
      let size = min(box.size.width, box.size.height)
      let line = active.first
      let next = line.map { $0 + 1 } ?? score.cues.firstIndex { $0.start > time }
      VStack(spacing: size * 0.045) {
        if let line {
          let cue = score.cues[line]
          current(cue)
            .font(displayFace(size * (large ? 0.134 : 0.112), 690))
            .lineLimit(3).minimumScaleFactor(0.32)
            .frame(height: box.size.height * 0.31)
            .shadow(color: .black.opacity(0.78), radius: 8, y: 3)
        }
        if let next, score.cues.indices.contains(next), score.cues[next].start - time < 8_000_000 {
          Text(verbatim: score.cues[next].text).font(
            .system(size: size * (compact ? 0.085 : 0.053), weight: .medium)
          )
          .lineLimit(2).minimumScaleFactor(0.5).foregroundStyle(.white.opacity(0.74))
        }
      }.multilineTextAlignment(.center).frame(
        width: box.size.width * 0.84, height: box.size.height * 0.55
      )
      .position(x: box.size.width / 2, y: box.size.height * 0.46)
    }
  }
  private func current(_ cue: Cue) -> Text {
    if cue.spans.isEmpty { return Text(verbatim: cue.text).foregroundColor(.white) }
    var text = AttributedString()
    for segment in cue.spans {
      var word = AttributedString(segment.text)
      word.foregroundColor =
        time < segment.start
        ? .white.opacity(0.6) : time < segment.end ? Color(red: 1, green: 0.83, blue: 0.43) : .white
      text.append(word)
    }
    return Text(text)
  }
}
