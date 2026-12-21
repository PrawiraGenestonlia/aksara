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
