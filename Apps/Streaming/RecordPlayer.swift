import AksaraKit
import AksaraServices
import SwiftUI

private func pressing(_ title: String) -> Int {
  // Consecutively numbered tracks and long playlists still get different jackets.
  // Use stable bits for the label, ink, motif and direction on every platform.
  let code = title.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
  let mixed = (code ^ (code >> 16)) &* 0x7feb_352d
  return Int(mixed ^ (mixed >> 15))
}

let ivory = Color(pigment: 0xfff1dc)
let brass = Color(pigment: 0xf4c183)

/// Room light comes from above. Only the paper label and spindle highlights
/// travel with a spinning record, leaving the lacquer's reflection stationary.
struct Pressing: View {
  let title: String
  let side: CGFloat
  var rotation: Double = 0
  var printed: Double = 1
  private var tint: Color {
    Color(
      pigment: [0xdf5036, 0x499b93, 0xe98454, 0xe3ba65, 0x7a89b9, 0xd697a0][pressing(title) % 6])
  }
  var body: some View {
    ZStack {
      Canvas { ctx, size in
        let s = size.width
        let center = CGPoint(x: s / 2, y: s / 2)
        func ring(_ r: CGFloat) -> Path {
          Path(
            ellipseIn: CGRect(
              x: (0.5 - r) * s, y: (0.5 - r) * s, width: r * 2 * s, height: r * 2 * s))
        }
        let grooves = Gradient(stops: [
          .init(color: Color(white: 0.05), location: 0),
          .init(color: Color(white: 0.11), location: 0.057),
          .init(color: Color(white: 0.29), location: 0.115),
          .init(color: Color(white: 0.20), location: 0.145),
          .init(color: Color(white: 0.055), location: 0.216),
          .init(color: Color(white: 0.075), location: 0.36),
          .init(color: Color(white: 0.285), location: 0.409),
          .init(color: Color(white: 0.08), location: 0.48),
          .init(color: Color(white: 0.045), location: 0.55),
          .init(color: Color(white: 0.115), location: 0.63),
          .init(color: Color(white: 0.037), location: 0.72),
          .init(color: Color(white: 0.16), location: 0.885),
          .init(color: Color(white: 0.46), location: 0.917),
          .init(color: Color(white: 0.19), location: 0.951),
          .init(color: Color(white: 0.05), location: 1),
        ])
        ctx.fill(ring(0.5), with: .color(.black))
        ctx.fill(ring(0.497), with: .conicGradient(grooves, center: center, angle: .degrees(-18)))
        let n = min(110, max(12, Int(s * 0.25)))
        for i in 0..<n {
          let r = 0.208 + CGFloat(i) / CGFloat(n) * 0.276
          let strength: Double = (i % 11 == 0) ? 0.68 : 0.3
          ctx.stroke(
            ring(r), with: .color(.black.opacity(strength)), lineWidth: s * 0.155 / CGFloat(n))
        }
        for r in [0.171, 0.187, 0.206, 0.484, 0.491, 0.498] {
          ctx.stroke(
            ring(r), with: .color(.white.opacity(r > 0.495 ? 0.4 : 0.16)),
            lineWidth: max(0.4, s * 0.0016))
        }
      }
      ZStack {
        if printed < 1 { Circle().fill(Color(pigment: 0xbfaf94)) }
        Circle().fill(tint).opacity(printed)
        Circle().strokeBorder(.black.opacity(0.42), lineWidth: side * 0.0019).padding(side * 0.009)
        Circle().trim(from: 0.13, to: 0.37).stroke(ivory.opacity(0.91), lineWidth: side * 0.018)
          .padding(side * 0.032)
        if side > 96 {
          AksaraMark().frame(width: side * 0.07, height: side * 0.07).offset(y: -side * 0.084)
          Text("A").font(.system(size: side * 0.026, weight: .bold, design: .monospaced))
            .foregroundStyle(.black.opacity(0.66)).offset(x: side * 0.096)
          Image(systemName: "waveform").font(.system(size: side * 0.024, weight: .bold))
            .foregroundStyle(.black.opacity(0.66)).offset(x: -side * 0.096)
        }
        Circle().strokeBorder(.black.opacity(0.25), lineWidth: 1).padding(side * 0.113)
        Circle().fill(Color(white: 0.036)).frame(width: side * 0.03, height: side * 0.03)
          .overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 0.7))
      }.frame(width: side * 0.326, height: side * 0.326).rotationEffect(.degrees(rotation))
    }.frame(width: side, height: side).accessibilityElement(children: .ignore).accessibilityHidden(
      true)
  }
}

/// Original jacket artwork for releases without a cover.
struct RecordSleeve: View {
  let title: String
  var body: some View {
    let k = pressing(title)
    let palette = [
      [0xd9b18f, 0x313032, 0xa44230], [0x1d3b4e, 0xeaae52, 0x9cafb7],
      [0x902e32, 0xecd9bd, 0xe0694e], [0xdbd6c2, 0x146b6c, 0x131c2f],
      [0x1a182b, 0xe38470, 0x776bb2], [0xd37749, 0x292735, 0xf6db95],
      [0x124948, 0xEFDCAC, 0xDA764C], [0xf8b75d, 0x81373c, 0x503258],
      [0x30304a, 0xE4DEC3, 0xB2DA9A], [0xb84534, 0xf4d999, 0x5d202b],
      [0x7c384a, 0xfac9a3, 0x251b2b], [0xefe1bb, 0x15263a, 0xcf3c28],
      [0x262526, 0xc4ddcc, 0xdb635c], [0x20446d, 0xded6c0, 0x72999d],
    ][(k >> 11) % 14].map(Color.init(pigment:))
    Canvas { ctx, size in
      let s = size.width
      ctx.scaleBy(x: s / 200, y: s / 200)
      ctx.fill(Path(CGRect(x: 0, y: 0, width: 200, height: 200)), with: .color(palette[0]))
      let layer = ctx
      if (k >> 19) & 1 != 0 {
        ctx.translateBy(x: 200, y: 0)
        ctx.scaleBy(x: -1, y: 1)
      }
      let phase = CGFloat((k >> 22) % 100) / 100
      for j in 0..<16 {
        let i = CGFloat(j)
        let stroke = palette[j < 8 ? 1 : 2]
        switch k % 10 {
        case 0:
          ctx.stroke(
            Path(
              ellipseIn: CGRect(
                x: 20 + i * 4, y: 60 + i * 2, width: 184 - i * 7, height: 156 - i * 4)),
            with: .color(stroke), lineWidth: 2.5)
        case 1:
          var curve = Path()
          curve.move(to: CGPoint(x: -12, y: 68 + i * 8))
          curve.addCurve(
            to: CGPoint(x: 212, y: 64 + i * 9), control1: CGPoint(x: 54, y: 0 + i * 14),
            control2: CGPoint(x: 127, y: 189 - i * 2))
          ctx.stroke(curve, with: .color(stroke), lineWidth: 4)
        case 2:
          ctx.fill(
            Path(ellipseIn: CGRect(x: 20 + i * 6, y: 53 + i * 5, width: 99, height: 100)),
            with: .color(palette[j % 2 + 1]))
        case 3:
          let x = 14 + i * 11
          let y = 73 + 22 * sin(i * 0.5)
          ctx.fill(Path(CGRect(x: x, y: y, width: 8, height: 118)), with: .color(stroke))
        case 4:
          let d = 195 - i * 11
          let rect = CGRect(x: 100 - d * 0.5, y: 53 + i * 7, width: d, height: d)
          ctx.fill(Path(ellipseIn: rect), with: .color(palette[(j + 1) % 3]))
        case 5:
          let rect = CGRect(x: -29 + i * 8, y: 65 + i * 2, width: 156, height: 156)
          ctx.stroke(
            Path(roundedRect: rect, cornerRadius: 56), with: .color(stroke), lineWidth: 3.4)
        case 6:
          // Offset frames around an unprinted, off-centre opening.
          let radius = 110 - i * 6
          let x = 56 + phase * 88 + i * 1.5
          let rect = CGRect(x: x - radius, y: 56 + i * 5, width: radius * 2, height: radius * 2)
          ctx.stroke(
            Path(roundedRect: rect, cornerRadius: 7 + 2 * i), with: .color(stroke), lineWidth: 2.5)
        case 7:
          let x = i.truncatingRemainder(dividingBy: 4) * 52
          let y = 56 + floor(i / 4) * 39
          let rect = CGRect(x: x, y: y, width: 48, height: 36)
          ctx.fill(
            Path(roundedRect: rect, cornerRadius: (j + j / 4) % 2 == 0 ? 18 : 2),
            with: .color(palette[(j + j / 4) % 2 + 1]))
        case 8:
          let angle = (i + 0.5) * .pi / 16
          let origin = CGPoint(x: 36 + phase * 118, y: 60)
          var ray = Path()
          ray.move(to: origin)
          ray.addLine(to: CGPoint(x: origin.x + 200 * cos(angle), y: origin.y + 200 * sin(angle)))
          ray.addLine(
            to: CGPoint(
              x: origin.x + 200 * cos(angle + 0.12), y: origin.y + 200 * sin(angle + 0.12)))
          ray.closeSubpath()
          ctx.fill(ray, with: .color(stroke))
        default:
          var slope = Path()
          slope.move(to: CGPoint(x: -3, y: 179 - i * 6))
          slope.addLine(to: CGPoint(x: 69, y: 77 + i * 7))
          slope.addLine(to: CGPoint(x: 154, y: 185 - i * 8))
          slope.addLine(to: CGPoint(x: 202, y: 92 + i * 6))
          ctx.stroke(slope, with: .color(stroke), lineWidth: 4)
        }
      }
      ctx = layer
      ctx.draw(
        Text(verbatim: title).font(.system(size: 17, weight: .bold, design: .serif))
          .foregroundStyle(palette[1]), in: CGRect(x: 12, y: 12, width: 178, height: 48))
    }.clipped().accessibilityHidden(true)
  }
}

/// Same visible print in the rack, an open gatefold, the player and the intro.
struct Jacket: View {
  let url: URL?
  let title: String
  let side: CGFloat
  var body: some View {
    AsyncImage(url: url) { phase in
      if let image = phase.image {
        image.resizable().scaledToFit()
      } else {
        RecordSleeve(title: title)
      }
    }
    .id(url).frame(width: side, height: side).background(Color(white: 0.1))
    .overlay {
      LinearGradient(
        stops: [
          .init(color: .black.opacity(0.36), location: 0),
          .init(color: .white.opacity(0.3), location: 0.007),
          .init(color: .black.opacity(0.25), location: 0.016),
          .init(color: .clear, location: 0.023),
          .init(color: .white.opacity(0.07), location: 0.07),
          .init(color: .clear, location: 0.36),
          .init(color: .clear, location: 0.985),
          .init(color: .black.opacity(0.20), location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }
    .clipShape(RoundedRectangle(cornerRadius: side * 0.012))
    .overlay(
      RoundedRectangle(cornerRadius: side * 0.012).strokeBorder(
        .white.opacity(0.19), lineWidth: 0.7)
    )
    .background(Color(white: 0.14).offset(y: 1))
    .accessibilityHidden(true)
  }
}

struct RecordSet: View {
  let title: String
  let url: URL?
  let side: CGFloat
  var reveal: Double
  var rotation: Double = 0
  var tilt: Double = 0
  var body: some View {
    ZStack {
      Pressing(title: title, side: side * 0.952, rotation: rotation)
        .offset(x: side * reveal * 0.5)
        .shadow(color: .black.opacity(0.65), radius: side * 0.042, x: side * 0.02, y: side * 0.025)
      Jacket(url: url, title: title, side: side)
        .shadow(color: .black.opacity(0.62), radius: side * 0.026, x: side * 0.025, y: side * 0.014)
        .rotation3DEffect(
          .degrees(tilt), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.42
        )
        .offset(x: -side * reveal * 0.5)
    }.frame(width: side * (1 + reveal), height: side)
      .accessibilityHidden(true)
  }
}

struct RecordWall: View {
  var body: some View {
    GeometryReader { box in
      ZStack {
        Color(pigment: 0x191714)
        RadialGradient(
          colors: [Color(pigment: 0x5d4938), Color(pigment: 0x322a24), Color(pigment: 0x151414)],
          center: UnitPoint(x: 0.44, y: 0.08), startRadius: 0,
          endRadius: max(box.size.width, box.size.height) * 0.9)
        LinearGradient(
          colors: [.black.opacity(0.57), .clear, .clear, .black.opacity(0.36)],
          startPoint: .leading, endPoint: .trailing)
        FilmGrain().opacity(0.85)
      }
    }.ignoresSafeArea().allowsHitTesting(false)
  }
}

/// Quarter-sawn timber. A continuous lip crosses the row. The band of contact
/// shadow extends below it, leaving each title in the same place as the disc lifts.
struct Ledge: View {
  var body: some View {
    GeometryReader { box in
      VStack(spacing: 0) {
        LinearGradient(
          colors: [Color(pigment: 0x47332b), Color(pigment: 0x977052)], startPoint: .top,
          endPoint: .bottom
        )
        .frame(height: box.size.height * 0.4)
        ZStack {
          LinearGradient(
            colors: [Color(pigment: 0xca9570), Color(pigment: 0x805136), Color(pigment: 0x53331f)],
            startPoint: .top, endPoint: .bottom)
          Canvas { c, size in
            let w = size.width
            let h = size.height
            for n in 0..<36 {
              var grain = Path()
              let i = CGFloat(n)
              let y = h * (0.5 + 0.53 * sin(i * 2.81))
              grain.move(to: CGPoint(x: 0, y: y))
              grain.addCurve(
                to: CGPoint(x: w, y: y + h * 0.12 * cos(i)),
                control1: CGPoint(x: w * 0.38, y: y + h * 0.26 * sin(2 * i)),
                control2: CGPoint(x: w * 0.61, y: y - h * 0.33 * cos(i)))
              c.stroke(
                grain, with: .color(n % 3 == 0 ? .white.opacity(0.12) : .black.opacity(0.21)),
                lineWidth: max(0.32, h * 0.044))
            }
          }.clipped()
        }.overlay(alignment: .top) { Color.white.opacity(0.38).frame(height: 1) }
      }
      .overlay(
        LinearGradient(
          colors: [.black.opacity(0.45), .clear, .clear, .black.opacity(0.45)],
          startPoint: .leading, endPoint: .trailing)
      )
      .shadow(color: .black.opacity(0.85), radius: 8, y: 9)
    }.accessibilityHidden(true).allowsHitTesting(false)
  }
}

/// Both sides of the handoff share the same landing position, even when
/// the text next to the deck wraps, rotates or resizes.
private struct Unboxing {
  let side: CGFloat
  let center: CGPoint
  var disc: CGPoint { CGPoint(x: center.x + side * 0.435, y: center.y) }
  init(_ size: CGSize) {
    side = min(size.width * 0.43, size.height * 0.46)
    center = CGPoint(x: size.width * 0.5, y: size.height * 0.454)
  }
}

/// The needle sweeps from the lead-in groove toward the runout. Slow visual
/// rotation keeps the paper mark legible across the room.
struct Instrumental: View {
  let track: PlayingTrack
  let position: Micros
  let visibility: Double
  let still: Bool
  let lowLight: Bool
  let controls: Bool
  let exchange: RecordMotion
  let outgoing: String?
  let sleeve: String?
  let waiting: Bool

  private func vinyl(
    _ title: String, size s: CGFloat, distance d: Double, rotation: Double, alpha: Double,
    printed: Double = 1
  ) -> some View {
    Pressing(title: title, side: s, rotation: rotation, printed: printed)
      .rotation3DEffect(.degrees(19 * d), axis: (x: 0.26, y: 1, z: 0), perspective: 0.44)
      .shadow(
        color: .black.opacity(0.78), radius: s * (0.022 + abs(d) * 0.064), x: -s * d * 0.08,
        y: s * (0.016 + abs(d) * 0.1)
      )
      .offset(x: s * d * 1.18, y: -s * 0.105 * sin(.pi * abs(d)))
      .opacity(alpha)
  }

  private func table(_ s: CGFloat, _ progress: Double, _ turn: Double, from source: Unboxing)
    -> some View
  {
    let travel = exchange.direction
    let arrival = exchange.arrival
    let lift = waiting && outgoing == nil ? 1 : exchange.lift
    return ZStack {
      Circle().fill(Color(white: 0.057))
        .overlay(
          Circle().strokeBorder(
            AngularGradient(colors: [.gray, .black, ivory, .black, .gray], center: .center),
            lineWidth: s * 0.008)
        )
        .overlay(
          Circle().inset(by: s * 0.016).strokeBorder(
            ivory.opacity(0.4),
            style: StrokeStyle(lineWidth: s * 0.009, dash: [s * 0.0055, s * 0.012]))
        )
        .overlay(Circle().inset(by: s * 0.035).stroke(.black, lineWidth: s * 0.009))
        .overlay(Circle().inset(by: s * 0.215).stroke(.white.opacity(0.08), lineWidth: 1))
        .frame(width: s * 1.075, height: s * 1.075)
        .shadow(color: .black.opacity(0.8), radius: s * 0.065, y: s * 0.067)
      if let outgoing, exchange.exit < 1 {
        vinyl(
          outgoing, size: s, distance: -travel * exchange.exit,
          rotation: exchange.outgoingAngle - travel * exchange.exit * 76,
          alpha: min(1, (1 - exchange.exit) * 2))
      }
      if let sleeve, exchange.placement < 1 {
        GeometryReader { proxy in
          let dest = proxy.frame(in: .named("recordStage"))
          let remaining = 1 - exchange.placement
          let scale = 1 + (source.side * 0.952 / s - 1) * remaining
          let arch = sin(.pi * remaining)
          vinyl(sleeve, size: s, distance: 0, rotation: turn + 96 * remaining, alpha: 1)
            .scaleEffect(scale)
            .rotation3DEffect(.degrees(-11 * arch), axis: (x: 0.24, y: 1, z: 0), perspective: 0.45)
            .offset(
              x: (source.disc.x - dest.midX) * remaining,
              y: (source.disc.y - dest.midY) * remaining - arch * s * 0.14)
        }.frame(width: s, height: s).transaction { $0.animation = nil }
      } else if arrival > 0 {
        vinyl(
          waiting ? "" : sleeve ?? track.song.title, size: s, distance: travel * (1 - arrival),
          rotation: turn + travel * (1 - arrival) * 76, alpha: min(1, arrival * 3),
          printed: waiting ? 0 : max(0, (arrival - 0.58) / 0.42))
      }
      if arrival == 0 && exchange.exit == 1 {
        Circle().fill(AngularGradient(colors: [.gray, ivory, .black, .gray], center: .center))
          .frame(width: s * 0.025, height: s * 0.025)
      }
      stylus(s).rotationEffect(
        .degrees((9 + progress * 20) * (1 - lift) - 21 * lift), anchor: UnitPoint(x: 0.91, y: 0.065)
      )
    }.frame(width: s, height: s)
  }

  var body: some View {
    GeometryReader { box in
      let w = box.size.width
      let h = box.size.height
      let wide = w > h * 1.14
      let s = min(w * (wide ? 0.325 : 0.59), h * (wide ? controls ? 0.455 : 0.61 : 0.329))
      let turn = still ? 0 : Double(position) / 1e6 * 39
      let progress =
        still ? 0 : min(1, max(0, Double(position) / Double(max(1, track.song.duration))))
      let layout =
        wide
        ? AnyLayout(HStackLayout(spacing: s * 0.18)) : AnyLayout(VStackLayout(spacing: s * 0.14))
      ZStack {
        RadialGradient(
          colors: [.black.opacity(0.78), .black.opacity(0.54), .clear], center: .center,
          startRadius: s * 0.27, endRadius: max(w, h) * 0.68)
        layout {
          table(s, progress, turn, from: Unboxing(box.size))
            .scaleEffect(still ? 1 : 0.87 + 0.13 * visibility)
            .opacity(lowLight ? 0.72 : 1)
          VStack(alignment: wide ? .leading : .center, spacing: s * 0.036) {
            Text(verbatim: track.song.title).font(
              .system(size: min(s * 0.206, w * 0.117), weight: .medium, design: .serif)
            )
            .tracking(-0.8).lineLimit(wide ? 3 : 2).minimumScaleFactor(0.42)
            Text(verbatim: track.artists).font(displayFace(max(14, s * 0.079), 560)).opacity(0.78)
              .lineLimit(2).minimumScaleFactor(0.75)
          }.frame(maxWidth: wide ? w * 0.392 : w * 0.86, alignment: wide ? .leading : .center)
            .multilineTextAlignment(wide ? .leading : .center).foregroundStyle(
              lowLight ? brass : ivory
            )
            .shadow(color: .black.opacity(0.72), radius: 12, y: 3)
            .offset(y: still ? 0 : s * 0.045 * (1 - exchange.arrival))
            .opacity(
              waiting ? 0 : max(0, (min(exchange.arrival, exchange.placement) - 0.62) / 0.38)
            ).accessibilityHidden(
              waiting)
        }
        .frame(width: w * 0.94, height: h * 0.67)
        .offset(y: controls ? -h * 0.052 : 0)
      }.frame(width: w, height: h)
    }.coordinateSpace(name: "recordStage").opacity(visibility).allowsHitTesting(false)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("turntable").accessibilityHidden(waiting)
  }

  private func stylus(_ s: CGFloat) -> some View {
    ZStack(alignment: .topLeading) {
      Circle().fill(.black).frame(width: s * 0.114, height: s * 0.114).offset(
        x: s * 0.853, y: s * 0.008)
      Circle().fill(
        LinearGradient(
          colors: [.gray, ivory, .gray, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
      )
      .frame(width: s * 0.083, height: s * 0.083).offset(x: s * 0.8685, y: s * 0.0235)
      Capsule().fill(
        LinearGradient(
          colors: [.black, ivory, .gray, .black], startPoint: .leading, endPoint: .trailing)
      )
      .frame(width: s * 0.018, height: s * 0.53).offset(x: s * 0.901, y: -s * 0.026)
      RoundedRectangle(cornerRadius: s * 0.01).fill(brass)
        .frame(width: s * 0.041, height: s * 0.088).rotationEffect(.degrees(18)).offset(
          x: s * 0.886, y: s * 0.457)
    }.frame(width: s, height: s, alignment: .topLeading).shadow(
      color: .black, radius: 3, x: 2, y: 5)
  }
}

/// While Spotify confirms the new item, keep the selected sleeve in view.
struct CueRecord: View {
  let item: Release
  let still: Bool
  @State private var raised = false
  var body: some View {
    GeometryReader { box in
      let source = Unboxing(box.size)
      let s = source.side
      ZStack {
        RecordSet(
          title: item.name, url: item.cover, side: s, reveal: raised ? 0.87 : 0.32,
          rotation: raised && !still ? 96 : 0, tilt: raised && !still ? -15 : 0
        )
        .position(source.center)
        Text(verbatim: item.name).font(.title2.weight(.medium)).lineLimit(2).multilineTextAlignment(
          .center
        )
        .frame(width: box.size.width * 0.84)
        .position(x: source.center.x, y: source.center.y + s * 0.5 + min(42, box.size.height * 0.1))
      }.frame(width: box.size.width, height: box.size.height)
    }.background(RecordWall()).ignoresSafeArea()
      .onAppear { withAnimation(still ? nil : .easeOut(duration: 0.57)) { raised = true } }
  }
}

/// A picture disc cut from the incoming World. Only the lacquer is drawn
/// here. The moving landscape through its centre is the live stage below.
struct WorldPressing: View {
  let track: PlayingTrack
  let colors: StageColors
  let position: Micros
  let visibility: Double
  let exchange: RecordMotion
  let waiting, controls: Bool
  var change: WorldExchange?

  var body: some View {
    GeometryReader { box in
      let w = box.size.width
      let a = min(exchange.arrival, exchange.placement)
      let slide = change?.slide ?? ((1 - a) * exchange.direction)
      let framing = RecordFraming(
        box.size, controls: controls, visibility: visibility,
        slide: slide, exchange: change != nil)
      let wide = framing.wide
      let d = framing.d
      let x = framing.x
      let y = framing.y
      let window =
        change?.departing == true && (change?.elapsed ?? 0) > 0
        ? max(0, min(1, (1 - visibility) * 5))
        : max(0, 1 - abs(slide) * 1.7)
      let entry = change != nil ? window : waiting ? 0 : max(0, min(1, (a - 0.50) * 2))
      let title = change?.title ?? entry
      let reveal = 1 - visibility
      let spindle = framing.spindle
      let turn = Double(position) / 1e6 * 0.52 + slide
      let radius = framing.radius
      let fade = min(1, visibility * 2.5)
      ZStack {
        Canvas { c, size in
          let area = Path(CGRect(origin: .zero, size: size))
          func circle(_ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: spindle.x - r, y: spindle.y - r, width: 2 * r, height: 2 * r))
          }
          var room = area
          room.addPath(circle(radius))
          // One window into the actual scene, with reflected light outside the rim.
          c.fill(room, with: .color(.black.opacity(fade)), style: .init(eoFill: true))
          c.fill(
            room,
            with: .radialGradient(
              Gradient(colors: [
                colors.flame.opacity(0.52 * fade * (1 - abs(slide))),
                colors.core.opacity(0.13 * fade * (1 - abs(slide))), .clear,
              ]),
              center: spindle, startRadius: radius * 0.85, endRadius: radius * 1.75),
            style: .init(eoFill: true))
          // Both pressings meet at the seam with matching unlit grooves.
          // The backing set changes while the centre labels are opaque.
          func record(_ spindle: CGPoint, _ entry: Double, _ turn: Double, _ lit: Bool) {
            func circle(_ r: CGFloat) -> Path {
              Path(
                ellipseIn: CGRect(x: spindle.x - r, y: spindle.y - r, width: 2 * r, height: 2 * r))
            }
            c.opacity = fade
            let edge = radius * (0.73 + 0.26 * reveal)
            var grooves = circle(radius)
            grooves.addPath(circle(edge))
            let tint = lit ? colors.ice : ivory
            let fill = lit ? colors.core : Color(white: 0.31)
            let label = lit ? colors.flame : Color(white: 0.45)
            let lacquer = Gradient(colors: [
              .black, Color(white: 0.09), tint.opacity(0.58), .black, .black, Color(white: 0.27),
              .black, .black, tint.opacity(0.43), Color(white: 0.16), .black, .black,
            ])
            c.fill(grooves, with: .color(.black.opacity(0.71)), style: .init(eoFill: true))
            c.fill(
              grooves,
              with: .conicGradient(
                lacquer, center: spindle,
                angle: .radians(-0.86 + sin(turn) * 0.13)), style: .init(eoFill: true))
            if entry < 1 {
              // The title is still unknown. Let the stylus catch the room light.
              var cover = c
              cover.opacity = fade * (1 - entry)
              cover.fill(circle(edge), with: .color(.black))
              cover.fill(
                circle(edge),
                with: .conicGradient(
                  Gradient(colors: [
                    paper, tint.opacity(0.34), paper, fill.opacity(0.48), paper,
                  ]),
                  center: spindle, angle: .radians(turn + 0.22)))
              cover.fill(circle(edge * 0.37), with: .color(label.opacity(0.7)))
            }
            let unit = max(0.48, d / 526)
            for i in 1...30 {
              let r = edge + (radius - edge) * Double(i) / 31
              c.stroke(
                circle(r), with: .color(i % 5 == 0 ? tint.opacity(0.33) : .white.opacity(0.14)),
                lineWidth: unit * 0.74)
            }
            let rim = Gradient(colors: [tint, .black, ivory, label, .black, tint])
            for r in [radius, edge, radius * 0.986] {
              c.stroke(
                circle(r), with: .conicGradient(rim, center: spindle, angle: .radians(turn)),
                lineWidth: (r == edge ? 2.4 : 1.35) * unit)
            }
            // A travelling glint and a short runout mark make the spin legible
            // while the camera inside the record stays level.
            var arc = Path()
            arc.addArc(
              center: spindle, radius: radius * 0.966, startAngle: .radians(turn),
              endAngle: .radians(turn + 0.18), clockwise: false)
            c.stroke(arc, with: .color(ivory), lineWidth: 2.8 * unit)
            let pin = d * 0.014 * visibility
            c.fill(circle(pin), with: .color(.black))
            c.stroke(circle(pin), with: .conicGradient(rim, center: spindle), lineWidth: unit * 2)
          }
          let roll = abs(slide)
          let neutral = min(1, roll * 1.25)
          let phase = turn.truncatingRemainder(dividingBy: 2 * .pi) * (1 - neutral) + 1.45 * neutral
          record(spindle, entry, phase, change == nil || roll < 0.76)
          if change != nil, roll > 0 {
            let travel = max(x, w - x) + d * 0.64
            let gap = (travel - d * 0.54) * (1 - roll) + d * 0.54
            let other = CGPoint(x: x + (slide < 0 ? gap : -gap), y: spindle.y)
            record(other, 0, 1.45 + (1 - roll) * (slide < 0 ? -1 : 1), false)
          }
        }
        VStack(alignment: wide ? .leading : .center, spacing: d * 0.035) {
          Text(verbatim: track.song.title)
            .font(.system(size: min(w * 0.109, d * 0.165), weight: .medium, design: .serif))
            .tracking(-0.8).lineLimit(wide ? 3 : 2).minimumScaleFactor(0.42)
          Text(verbatim: track.artists).font(displayFace(max(15, d * 0.062), 540))
            .opacity(0.78).lineLimit(2).minimumScaleFactor(0.68)
        }
        .multilineTextAlignment(wide ? .leading : .center)
        .frame(width: w * (wide ? 0.37 : 0.86), alignment: wide ? .leading : .center)
        .foregroundStyle(ivory).shadow(color: .black.opacity(0.68), radius: 9, y: 2)
        .position(x: w * (wide ? 0.744 : 0.5), y: wide ? y : y + d * 0.76)
        .offset(y: d * (0.06 * (1 - title) - 0.13 * reveal))
        .opacity(title * max(0, 1 - reveal * 3.25)).accessibilityHidden(waiting)
      }
    }.clipped().allowsHitTesting(false).accessibilityElement(children: .combine)
      .accessibilityIdentifier("turntable").accessibilityHidden(waiting)
  }
}
