import SwiftUI

extension StudioCanvas {

  func rain() {
    grad(frame, [p.core, p.ground], at(0.06, 0.08), at(1, 0.69))
    for i in 0..<12 {
      glow(
        at(0.5 + 0.56 * cos(Double(i) * 4 + t * 0.36), 0.82 + 0.14 * sin(Double(i))), 0.21,
        i % 4 == 0 ? p.ice : p.flame, 0.43)
    }
    for n in 0..<167 {
      let k = rnd(n)
      let y = frac(rnd(n + 176) + t * (0.05 + 0.47 * pow(k, 4))) * 1.22 - 0.11
      let x = frac(rnd(n + 13) + y * 0.074)
      let c = at(x, y)
      let r = 0.001 + 0.011 * pow(k, 3)
      let from = off(c, -0.018 * k, -0.19 * k)
      ctx.stroke(
        path([from, c]),
        with: .linearGradient(
          Gradient(colors: [.clear, p.flame.opacity(0.49)]), startPoint: from, endPoint: c),
        lineWidth: hair)
      fill(oval(c, r, 1.32 * r), p.ground, 0.46)
      fill(oval(off(c, 0, r * 0.81), r * 0.72, r * 0.34), p.ice, 0.57)
    }
  }
  func snow() {
    grad(frame, [p.core, p.ground], at(0.24, -0.35), at(0.46, 0.66))
    for i in 0..<3 {
      let k = Double(i)
      let points = (0...72).map { j in
        let x = Double(j) / 72
        return at(x, 0.82 + 0.078 * k + 0.11 * sin(3 * x + k * 3 + t * 0.22))
      }
      grad(path(points + [at(1, 1.18), at(0, 1.18)]), [.white, p.core], at(0, 0.77), at(0, 1.24))
    }
    for i in 0..<162 {
      let k = Double(i)
      let x = rnd(i) + 0.054 * cos(t * 1.11 + 0.23 * k)
      let y = frac(rnd(i + 152) + t * (0.05 + 0.16 * rnd(i + 117)))
      let r = 0.001 + 0.013 * pow(rnd(i + 19), 6)
      fill(oval(at(x, y), r), .white, 0.8)
    }
  }
  func aurora() {
    speckle(156, p.ice)
    for n in 0..<102 {
      let u = Double(n) / 101
      let x = 1.4 * u - 0.2
      let y = 0.26 + 0.13 * cos(x * 6 + t * 0.7) + 0.057 * sin(x * 11 - t * 1.2)
      let length = 0.28 + 0.17 * sin(t + x * 3) + rnd(n) * 0.14
      let r = 0.031 + 0.012 * beat
      let ray = path([
        at(x, y), at(x + r, y + 0.012), at(x + r + 0.27, y - length), at(x + 0.24, y - length),
      ])
      grad(
        ray, [.clear, p.flame.opacity(0.27), p.ice.opacity(0.16), .clear], at(x, y + 0.01),
        at(x, y - length))
    }
    glow(at(0.6, 1), 0.81, p.core, 0.7)
    fill(
      path(
        (0...150).map { n in
          let u = Double(n) / 150
          return at(u, 0.88 + ridge(u, 0.5) * 0.64)
        } + [at(1, 1.1), at(0, 1.1)]), p.ground)
  }
  func fire() {
    glow(at(0.21, 0.97), 0.81, p.core, 0.76)
    for i in 0..<66 {
      let u = Double(i) / 65
      let c = at(u * 0.6 - 0.12, 1.12)
      let y = 0.65 + 0.21 * cos(t * 1.22 + u * 8) + 0.09 * cos(u * 24 - t * 1.7) - 0.05 * beat
      let tip = at(u * 0.48 - 0.03 + 0.047 * cos(t * 2 + u * 5), y)
      var flame = Path()
      flame.move(to: c)
      flame.addCurve(to: tip, control1: off(c, 0.28, -0.23), control2: off(tip, -0.27, 0.18))
      flame.addCurve(
        to: off(c, 0.19, 0), control1: off(tip, -0.18, 0.16), control2: off(c, 0.43, -0.27))
      grad(flame, [p.ice.opacity(0.32), p.flame.opacity(0.19), .clear], c, tip)
    }
    for n in 0..<129 {
      let y = frac(rnd(n) - t * 0.16)
      let c = at(rnd(n + 108) * 0.61 + 0.064 * cos(t * 1.43 + Double(n)), y)
      glow(c, 0.006 + 0.007 * rnd(n), p.ice, y)
    }
  }
  func cloud() {
    grad(frame, [p.ice.opacity(0.43), p.ground, p.flame], at(0, 0), at(0.31, 1.2))
    let sun = at(0.79, 0.26 + 0.073 * sin(t * 0.51))
    glow(sun, 0.54, .white, 0.56)
    fill(oval(sun, 0.099), .white, 0.93)
    for i in 0..<38 {
      let x = frac(rnd(i) + t * (0.012 + 0.014 * rnd(i + 21))) * 1.6 - 0.3
      let c = at(x, 0.65 + 0.32 * rnd(i + 27))
      let r = 0.18 + 0.24 * rnd(i + 183)
      var g = ctx
      g.translateBy(x: c.x, y: c.y)
      g.scaleBy(x: 1, y: 0.46)
      g.fill(
        oval(.zero, r),
        with: .radialGradient(
          Gradient(colors: [i % 3 == 0 ? p.core.opacity(0.7) : .white.opacity(0.72), .clear]),
          center: .zero, startRadius: 0, endRadius: m * r))
    }
  }
  func tide() {
    grad(frame, [p.core, p.ground], at(0.84, 0), at(0.16, 1))
    for i in 0..<9 {
      let u = (Double(i) + frac(t * 0.486)) / 9
      var shore = [CGPoint]()
      for n in 0...120 {
        let x = Double(n) / 120
        let y =
          1.74 * u - 0.28 + 0.101 * sin(x * 6 + u * 3) + 0.014 * sin(x * 23 + t) + 0.004
          * cos(x * 87 + t)
        shore.append(at(x, y))
      }
      let sea = path(shore + [at(1, 1.3), at(0, 1.3)])
      grad(
        sea, [p.flame, p.core.opacity(0.62), p.ground.opacity(0.69)], shore[60],
        off(shore[60], 0, 0.28))
      stroke(path(shore), p.ice, 0.62 + beat * 0.18, 1.65)
    }
  }

}
