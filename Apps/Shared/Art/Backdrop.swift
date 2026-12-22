import SwiftUI

/// Normalized coordinates keep the composition in frame. Shapes and type use
/// the shorter dimension for constant proportions on portrait and wide screens.
struct ChromaticField: View {
  let design: StageDesign
  let time: Double
  let inks: StageColors
  let breath: Double
  var opening: Double = 0.35
  var body: some View {
    Canvas { context, size in
      guard size.width > 0, size.height > 0 else { return }
      let clock = time * design.speed + Double(design.seed % 47)
      let zoom = 1 + breath * (0.009 + 0.00009 * Double(design.direction.energy))
      context.translateBy(x: size.width * (1 - zoom) / 2, y: size.height * (1 - zoom) / 2)
      context.scaleBy(x: zoom, y: zoom)
      let paint = StudioCanvas(
        ctx: context, w: size.width, h: size.height, t: clock, beat: breath, p: inks,
        seed: design.seed, detail: design.direction.lobes, opening: opening)
      paint.render(design.edition)
    }.accessibilityHidden(true)
  }
}

struct StudioCanvas {
  let ctx: GraphicsContext
  let w, h, t, beat: Double
  let p: StageColors
  let seed, detail: Int
  var opening: Double = 0.35
  var m: Double { min(w, h) }
  var tau: Double { 2 * .pi }
  var frame: Path { Path(CGRect(x: 0, y: 0, width: w, height: h)) }
  var hair: Double { max(0.48, m * 0.0011) }
  var swell: Double { 0.5 + 0.5 * sin(t) }
  func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
  func off(_ a: CGPoint, _ x: Double, _ y: Double) -> CGPoint {
    CGPoint(x: a.x + m * x, y: a.y + m * y)
  }
  func polar(_ a: CGPoint, _ r: Double, _ theta: Double) -> CGPoint {
    off(a, r * cos(theta), r * sin(theta))
  }
  func rnd(_ n: Int) -> Double {
    let x = sin(Double((seed % 991) + n * 2659) * 19.381) * 87123.777
    return x - floor(x)
  }
  func frac(_ x: Double) -> Double { x - floor(x) }
  func rect(_ x: Double, _ y: Double, _ dx: Double, _ dy: Double) -> Path {
    Path(CGRect(x: x * w, y: y * h, width: w * dx, height: h * dy))
  }
  func oval(_ c: CGPoint, _ rx: Double, _ ry: Double? = nil, angle: Double = 0) -> Path {
    let y = ry ?? rx
    let path = Path(ellipseIn: CGRect(x: -rx * m, y: -y * m, width: 2 * rx * m, height: 2 * y * m))
    return path.applying(CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle))
  }
  func path(_ points: [CGPoint], closed: Bool = false) -> Path {
    var shape = Path()
    shape.addLines(points)
    if closed { shape.closeSubpath() }
    return shape
  }
  func fill(_ path: Path, _ color: Color, _ alpha: Double = 1) {
    ctx.fill(path, with: .color(color.opacity(alpha)))
  }
  func stroke(_ path: Path, _ color: Color, _ alpha: Double = 1, _ width: Double = 1) {
    ctx.stroke(path, with: .color(color.opacity(alpha)), lineWidth: hair * width)
  }
  func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ alpha: Double = 1, _ width: Double = 1) {
    stroke(path([a, b]), color, alpha, width)
  }
  func grad(_ path: Path, _ colors: [Color], _ a: CGPoint, _ b: CGPoint) {
    ctx.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: a, endPoint: b))
  }
  func glow(_ c: CGPoint, _ r: Double, _ color: Color, _ strength: Double = 1) {
    ctx.fill(
      oval(c, r),
      with: .radialGradient(
        Gradient(colors: [color.opacity(strength), color.opacity(strength * 0.34), .clear]),
        center: c, startRadius: 0, endRadius: m * r))
  }
  func ball(_ c: CGPoint, _ r: Double, _ color: Color, _ shadow: Color) {
    ctx.fill(
      oval(c, r),
      with: .radialGradient(
        Gradient(colors: [color, color.opacity(0.88), shadow]),
        center: off(c, -r * 0.48, -r * 0.66), startRadius: 0, endRadius: m * r * 1.74))
  }
  func speckle(_ count: Int, _ color: Color, _ height: Double = 1) {
    for i in 0..<count {
      let k = Double(i)
      let pos = at(rnd(i) + 0.013 * cos(k + t), rnd(i + 532) * height + 0.012 * sin(t * 0.68 + k))
      let r = 0.00055 + 0.0017 * rnd(i + 67)
      fill(oval(pos, r), color, 0.18 + 0.54 * pow(sin(k + t * 0.53), 2))
    }
  }
  func render(_ scene: Edition) {
    fill(frame, p.ground)
    switch scene {
    case .solstice: solstice()
    case .twin: twin()
    case .saturn: saturn()
    case .phases: phases()
    case .constellation: constellation()
    case .meteor: meteor()
    case .mountain: mountain()
    case .sea: sea()
    case .sands: sands()
    case .forest: forest()
    case .skyline: skyline()
    case .birds: birds()
    case .arcade: arcade()
    case .tower: tower()
    case .blind: blind()
    case .stairs: stairs()
    case .window: window()
    case .hall: hall()
    case .vinyl: vinyl()
    case .folds: folds()
    case .fan: fan()
    case .tiles: tiles()
    case .collage: collage()
    case .riso: riso()
    case .bloom: bloom()
    case .seeds: seeds()
    case .branch: branch()
    case .jelly: jelly()
    case .frond: frond()
    case .lotus: lotus()
    case .prism: prism()
    case .glass: glass()
    case .bokeh: bokeh()
    case .silk: silk()
    case .lens: lens()
    case .mirror: mirror()
    case .contours: contours()
    case .rosette: rosette()
    case .knots: knots()
    case .sound: sound()
    case .print: print()
    case .balance: balance()
    case .dots: dots()
    case .grid: grid()
    case .dust: dust()
    case .scan: scan()
    case .spiral: spiral()
    case .pendulum: pendulum()
    case .rain: rain()
    case .snow: snow()
    case .aurora: aurora()
    case .fire: fire()
    case .cloud: cloud()
    case .tide: tide()
    case .fault: fault()
    case .staticPrint: staticPrint()
    case .sonar: sonar()
    case .ribbons: ribbons()
    case .sink: sink()
    case .levity: levity()
    case .emulsion: emulsion()
    case .lancet: lancet()
    case .harvest: harvest()
    case .velocity: velocity()
    case .jubilee: jubilee()
    }
  }
}

struct FilmGrain: View {
  private static let noise: CGImage? = {
    let side = 256
    var seed: UInt64 = 117
    var bytes = [UInt8](repeating: 0, count: side * side)
    for i in bytes.indices {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      bytes[i] = UInt8(truncatingIfNeeded: seed >> 40)
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
    return CGImage(
      width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
      bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }()

  var body: some View {
    if let noise = Self.noise {
      Image(decorative: noise, scale: 1).resizable(resizingMode: .tile).interpolation(.none)
        .opacity(0.072).allowsHitTesting(false).accessibilityHidden(true)
    }
  }
}

extension StudioCanvas {
  func fault() {
    let split = 0.29 + 0.05 * sin(t)
    glow(at(split, 0.43), 0.74, p.flame, 0.69)
    for i in -7...11 {
      let d = Double(i)
      let x = split + d * 0.088
      let j = 0.018 * sin(t * 1.4 + d) + 0.09 * rnd(i)
      let h = 0.38 + 0.18 * cos(d * 0.85) + j
      let a = at(x + 0.09, h)
      let b = at(x + 0.165, h - j)
      let c = at(x - 0.13, 1.1)
      grad(
        path([a, b, at(x - 0.055, 1.1), c], closed: true),
        [i == 0 ? p.ice : p.core, p.ground], a, c)
      line(a, b, p.flame, 0.98, 2)
      let g = off(a, 0.03, -0.054 - beat * 0.04)
      let f = at(x + 0.23, -0.1)
      grad(
        path([g, off(b, 0.03, -0.12), off(f, 0.07, 0), f], closed: true),
        [p.ground, p.core, p.ground], g, f)
      line(g, f, p.flame, 0.34)
    }
  }

  func staticPrint() {
    glow(at(0.76, 0.32), 0.67, p.core)
    for i in 0..<68 {
      let d = Double(i)
      let y = frac(d / 68 + 0.054 * t)
      let x = 0.77 + 0.09 * sin(13 * y + t) + (rnd(i) - 0.5) * (0.25 + 0.05 * beat)
      let reach = 0.42 * pow(rnd(i + 72), 4)
      fill(rect(x - reach, y, 0.66, 0.013), i % 7 == 0 ? p.ice : p.flame, 0.26 + 0.6 * rnd(i))
      fill(rect(0, y, rnd(i + 15) * 0.14, 0.003), p.core, 0.85)
      line(at(0, y), at(x - reach, y), p.ice, 0.11)
    }
  }

  func sonar() {
    let source = at(0.12, 0.38 + 0.15 * cos(0.46 * t))
    glow(source, 0.6, p.core)
    for i in 0..<6 {
      let f = frac(Double(i) / 6 + t * 0.102)
      for j in 0..<5 {
        let r = 1.62 * f + 0.002 * Double(j * j)
        stroke(
          oval(source, r, r * 0.91, angle: t * 0.2), j == 0 ? p.ice : p.flame,
          (1 - f) * (0.72 - Double(j) * 0.11), j == 1 ? 2.2 : 0.92)
      }
    }
    ball(source, 0.022 + beat * 0.012, p.pearl, p.flame)
    speckle(60, p.ice)
  }

  func ribbons() {
    glow(at(0.68, -0.1), 0.92, p.core)
    for i in -3...10 {
      let x = Double(i) * 0.13
      let a = at(x, 1.2)
      let b = at(x + 0.13, -0.2)
      let bend = 0.19 * sin(t + x * 6)
      var shape = Path()
      shape.move(to: a)
      shape.addCurve(to: b, control1: at(x + bend, 0.78), control2: at(x - bend, 0.25))
      shape.addCurve(
        to: a, control1: at(x - bend + 0.36, 0.27), control2: at(x + bend - 0.21, 0.76))
      let dye = i.isMultiple(of: 3) ? p.flame : p.core
      grad(shape, [p.ground, dye.opacity(0.49), p.ground, dye], a, b)
      stroke(shape, p.ice, 0.27)
    }
  }

  func sink() {
    let center = at(0.8 + 0.05 * sin(t), 0.66)
    glow(center, 0.86, p.core)
    for i in (1...26).reversed() {
      let k = Double(i) / 26
      let a = 0.42 * t + k * 5.6
      let eye = polar(center, k * 0.14, a)
      let iris = oval(eye, 0.91 * k, 0.68 * k, angle: a)
      grad(iris, [p.ground, p.core, p.ground], polar(eye, k, a), polar(eye, k, a + 3.14))
      stroke(iris, i % 6 == 0 ? p.ice : p.flame, 0.52 * (1 - k) + 0.16, 1.3)
    }
    glow(center, 0.074, p.ice, 0.53 + beat * 0.29)
  }

  func levity() {
    for i in 0..<10 {
      let x = rnd(i + 22)
      let y = rnd(i + 141) + 0.064 * sin(t + Double(i))
      let c = at(x, y)
      let r = 0.026 + 0.138 * rnd(i)
      fill(oval(at(x, 0.99), r, 0.012), p.core, 0.23)
      let stone = oval(c, r, r * 0.6, angle: 0.31 * sin(t + x * 10))
      grad(stone, [p.ground, p.core, p.flame], off(c, 0, -r * 0.53), off(c, 0, r * 0.68))
      stroke(stone, p.pearl, 0.4)
      line(off(c, 0, r * 0.65), at(x, 0.96), p.core, 0.46)
    }
  }

  func emulsion() {
    glow(at(0.7, 0.52), 0.95, p.core)
    for i in 0..<2 {
      let x = i == 0 ? 0.58 : -0.22
      for j in -1...3 {
        let y = (Double(j) - frac(t * (i == 0 ? 0.27 : 0.13))) * 0.47
        let pane = rect(x + 0.041, y, 0.334, 0.451)
        grad(pane, [p.flame.opacity(0.55), p.core, p.ground], at(x, y), at(x + 0.36, y + 0.35))
        glow(at(x + 0.28, y + 0.18), 0.12, p.ice, 0.53)
        for k in 0..<10 {
          let v = y + Double(k) * 0.047
          for u in [x, x + 0.39] { fill(rect(u, v, 0.023, 0.026), p.ice, 0.71) }
        }
      }
    }
    glow(at(0.94, 0.28 + 0.25 * sin(t)), 0.41, p.flame, 0.8)
  }

  func lancet() {
    let c = at(0.5, 0.1)
    for i in 0..<32 {
      let a = Double(i) * tau / 32 + 0.08 * t
      let tip = polar(c, 0.72 + 0.09 * sin(a * 8 + t), a)
      let petal = path(
        [c, polar(c, 0.36, a - 0.092), tip, polar(c, 0.36, a + 0.092)], closed: true)
      grad(petal, [p.ice, p.core, i.isMultiple(of: 2) ? p.flame : p.core, p.ground], c, tip)
      stroke(petal, p.ground, 0.9, 3)
    }
    for r in [0.11, 0.12, 0.37, 0.39, 0.58] { stroke(oval(c, r), p.ice, 0.62, 1.5) }
    glow(c, 0.37, p.ice, 0.45 + beat * 0.19)
  }

  func harvest() {
    fill(oval(at(0.21, 0.28), 0.18), p.core, 0.72)
    for i in 0..<26 {
      let x = Double(i) / 24
      let y = 0.23 + 0.54 * rnd(i) + 0.12 * x
      let a = -1.38 + 0.19 * sin(1.1 * t + 6 * x)
      let b = at(x, y)
      let ink = i.isMultiple(of: 3) ? p.ice : p.flame
      line(b, at(x - 0.13, 1.1), ink, 0.71, 1.6)
      for j in 0..<7 {
        let d = Double(j)
        let ear = polar(b, d * 0.023, a)
        let turn = a + (j.isMultiple(of: 2) ? -0.51 : 0.51)
        fill(oval(polar(ear, 0.029, turn), 0.034, 0.009, angle: turn), ink, 0.84)
        line(ear, polar(ear, 0.094, turn), ink, 0.65)
      }
    }
  }

  func velocity() {
    let focus = at(0.29, 0.42 + sin(t) * 0.053)
    glow(focus, 0.6, p.core)
    for i in 0..<78 {
      let a = (i.isMultiple(of: 2) ? Double.pi : 0) + (rnd(i) - 0.5) * 1.28
      let f = frac(t * 0.61 + rnd(i + 132))
      let start = polar(focus, 0.033 + 1.5 * f * f, a)
      let end = polar(focus, 0.15 + 1.86 * f * f, a)
      let ray = path([start, end, off(end, 0, f * 0.023 * rnd(i + 31))], closed: true)
      grad(ray, [p.core.opacity(0.1), i.isMultiple(of: 2) ? p.flame : p.ice], start, end)
    }
  }

  func jubilee() {
    for i in 0..<4 {
      let c = at([0.1, 0.83, 0.28, 0.97][i], [0.21, 0.79, 1.06, 0.03][i])
      let a = Double(i) + t * 0.08
      let r = 0.26 + sin(a * 3) * 0.093 + 0.023 * beat
      let dye = i.isMultiple(of: 2) ? p.flame : p.ice
      glow(c, r * 1.2, p.core)
      for j in 0..<44 {
        let turn = Double(j) * tau / 44 + a
        let length = r * (j.isMultiple(of: 2) ? 1.18 : 0.92)
        line(polar(c, 0.16 * r, turn), polar(c, length, turn), dye, 0.69, 1.5)
        fill(oval(polar(c, length, turn), 0.021, 0.005, angle: turn), dye)
      }
    }
  }
}
