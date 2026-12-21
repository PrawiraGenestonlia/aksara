import SwiftUI

/// The same three inks are used for the print, the room light and the transport.
struct Palette {
  let sky, middle, glow, sun: Color
  init(_ n: Int) {
    let colors: [UInt32] = [
      [0x191638, 0x745391, 0xf47656, 0xffefbb],
      [0x101635, 0x285a90, 0x5ac7c8, 0xe7fcff],
      [0x231036, 0x873e83, 0xed7180, 0xffdfab],
    ][abs(n % 3)]
    let values = colors.map { value in
      Color(
        red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
        blue: Double(value & 255) / 255)
    }
    sky = values[0]
    middle = values[1]
    glow = values[2]
    sun = values[3]
  }
}

struct RoomLight: View {
  let colors: Palette
  let moving: Bool
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.accessibilityReduceTransparency) private var solid
  @AppStorage("still") private var still = false

  var body: some View {
    TimelineView(
      .animation(
        minimumInterval: 1 / 15,
        paused: !moving || reduce || solid || still || ProcessInfo.processInfo.isLowPowerModeEnabled
      )
    ) { context in
      let t =
        moving && !reduce && !still && !solid ? context.date.timeIntervalSinceReferenceDate / 7 : 0
      ZStack {
        LinearGradient(
          colors: [colors.sky, Color(white: 0.034)], startPoint: .top, endPoint: .bottom)
        RadialGradient(
          colors: [colors.middle.opacity(0.78), .clear],
          center: UnitPoint(x: 0.14 + 0.2 * sin(t), y: 0.28), startRadius: 0, endRadius: 455)
        RadialGradient(
          colors: [colors.glow.opacity(0.48), .clear],
          center: UnitPoint(x: 0.95, y: 0.08 + 0.12 * cos(t)), startRadius: 0, endRadius: 370)
        RadialGradient(
          colors: [colors.glow.opacity(0.16), .clear], center: UnitPoint(x: 0.02, y: 0.9),
          startRadius: 0, endRadius: 300)
      }
    }.ignoresSafeArea().accessibilityHidden(true)
  }
}

/// An engraved landscape. Geometry is seeded per study so each cover stays stable across frames.
struct HorizonPrint: View {
  let index: Int
  var wide = false
  var body: some View {
    Canvas { ctx, size in
      let c = Palette(index)
      let w = size.width
      let h = size.height
      let all = Path(CGRect(origin: .zero, size: size))
      let horizon = h * (wide ? 0.69 : 0.64)
      let x = w * (wide ? 0.50 : [0.44, 0.63, 0.37][index % 3])
      let r = min(w, h) * (wide ? 0.205 : 0.195)
      let y = horizon - r * (wide ? 0.80 : 1.15)
      let center = CGPoint(x: x, y: y)
      var seed = UInt64(434 + index * 137)
      func random() -> Double {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(seed >> 32) / 4_294_967_296
      }
      ctx.fill(
        all,
        with: .linearGradient(
          Gradient(colors: [Color(white: 0.045), c.sky, c.middle, c.glow, c.sun]),
          startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
      ctx.fill(
        all,
        with: .radialGradient(
          Gradient(colors: [c.glow, c.glow.opacity(0.46), .clear]), center: center,
          startRadius: r * 0.8, endRadius: r * 2.1))
      for _ in 0..<155 {
        let rad = (random() * 1.7 + 0.5) * w / 420
        ctx.fill(
          Path(ellipseIn: CGRect(x: random() * w, y: random() * y, width: rad, height: rad)),
          with: .color(.white.opacity(random() * 0.7)))
      }
      for factor in [1.14, 1.21, 1.65, 1.67, 2.16] {
        let a = r * factor
        ctx.stroke(
          Path(ellipseIn: CGRect(x: x - a, y: y - a, width: 2 * a, height: 2 * a)),
          with: .color(c.sun.opacity(0.35)), lineWidth: 0.48)
      }
      let sun = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
      ctx.fill(
        sun,
        with: .linearGradient(
          Gradient(colors: [.white, c.sun, c.glow]), startPoint: CGPoint(x: x, y: y - r),
          endPoint: CGPoint(x: x, y: y + r)))
      if index % 3 == 1 {
        ctx.fill(
          Path(ellipseIn: CGRect(x: x - r * 1.36, y: y - r * 1.26, width: 2 * r, height: 2 * r)),
          with: .color(c.sky))
      }
      for layer in 0..<5 {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: horizon))
        let level = CGFloat(layer)
        var jitter: CGFloat = 0
        for step in 0...440 {
          let u = CGFloat(step) / 440
          let a = abs(u - x / w)
          let amplitude = h * (0.58 - level * 0.09)
          let phi = u * 9 + level * 3.4 + CGFloat(index) * 2
          jitter = jitter * 0.89 + (random() - 0.5) * h * 0.009
          let ridge = a * (0.70 + 0.35 * sin(phi) + 0.12 * sin(3 * phi) + 0.04 * cos(11 * phi))
          let height = amplitude * (ridge + (4 - level) * 0.021)
          path.addLine(to: CGPoint(x: w * u, y: min(horizon, horizon - height + jitter)))
        }
        path.addLine(to: CGPoint(x: w, y: horizon))
        path.closeSubpath()
        ctx.fill(path, with: .color(c.sky.opacity(0.33 + 0.16 * level)))
      }
      let sea = Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon))
      ctx.fill(
        sea,
        with: .linearGradient(
          Gradient(colors: [c.middle, c.sky, Color(white: 0.038)]),
          startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
      for _ in 0..<1650 {
        let f = random()
        let v = random()
        let width = w * (0.002 + 0.036 * random()) * (0.4 + f)
        let d = abs(v * w - x) / (r * (0.58 + f))
        let reflection = max(0, 1 - d)
        let point = CGRect(
          x: v * w - width / 2, y: horizon + f * (h - horizon), width: width,
          height: max(0.34, h * 0.002 * f))
        let alpha = (1 - f) * random() * (reflection * 0.85 + 0.14)
        ctx.fill(Path(point), with: .color((reflection > 0.24 ? c.sun : c.glow).opacity(alpha)))
      }
    }.drawingGroup().accessibilityHidden(true)
  }
}

struct TouchDown: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduce
  @AppStorage("still") private var still = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.contentShape(Rectangle())
      .scaleEffect(configuration.isPressed && !reduce && !still ? 0.96 : 1)
      .opacity(configuration.isPressed ? 0.65 : 1)
      .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
  }
}

extension View {
  @ViewBuilder func crystal<S: Shape>(_ shape: S) -> some View {
    if #available(iOS 26.0, *) {
      self.glassEffect(.regular, in: shape)
    } else {
      self.background(.ultraThinMaterial, in: shape).overlay(
        shape.stroke(.white.opacity(0.16), lineWidth: 0.7))
    }
  }
  func glassIcon() -> some View {
    self.font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).crystal(Circle())
  }
}
