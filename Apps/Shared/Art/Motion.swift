import SwiftUI

extension StudioCanvas {

  func contours() {
    for j in 0..<2 {
      let c = at(j == 0 ? 0.17 : 0.96, j == 0 ? 0.43 : 0.91)
      glow(c, 0.63, p.core, 0.48)
      for i in 0...37 {
        let u = Double(i) / 37
        let r = u * (j == 0 ? 0.54 : 0.42)
        let island = path(
          (0...128).map { n in
            let a = Double(n) * tau / 128
            let f =
              0.16 * cos(a * 4 + t * 0.59 + u * 3) + 0.12 * sin(a * 3 - t * 0.6) + 0.039
              * cos(11 * a + u * 7)
            return polar(c, r * (1 + f) + 0.025, a)
          }, closed: true)
        stroke(
          island, i % 6 == 0 ? p.ice : p.flame, 0.25 + 0.52 * (1 - u) + 0.11 * beat,
          i % 6 == 0 ? 1.64 : 0.78)
      }
    }
  }
  func rosette() {
    let c = at(0.77, 0.52)
    glow(c, 0.67, p.core, 0.48)
    for i in 0..<38 {
      let u = Double(i) / 38
      let a = t * 0.45 + u * 1.53
      let petals = Double(detail + 4)
      let points = (0...288).map { n in
        let v = Double(n) * tau / 288
        let theta = v + a * 0.38
        let r = 0.31 + 0.19 * sin(v * petals + a * 2.6) + 0.028 * sin(t + u * 4)
        return polar(c, r, theta)
      }
      stroke(path(points), i % 3 == 0 ? p.ice : p.flame, 0.43 + beat * 0.17, 0.86)
    }
  }
  func knots() {
    let c = at(0.5, 0.47)
    glow(c, 0.76, p.core, 0.45)
    for i in 0..<28 {
      let u = Double(i) / 27
      var line = Path()
      for n in 0...148 {
        let a = Double(n) * tau / 148
        let r = 0.39 + 0.17 * cos(a * 3 + t * 0.61 + u)
        let x = r * sin(a * 2 + t * 0.34 + 0.1 * u)
        let y = r * cos(a * 2 + t * 0.34 + 0.1 * u)
        let z = 0.21 * sin(a * 3 + t * 0.61 + u)
        let point = off(c, x * 1.22, y * cos(t * 0.39) + z * sin(t * 0.39))
        if n == 0 { line.move(to: point) } else { line.addLine(to: point) }
      }
      ctx.stroke(
        line,
        with: .linearGradient(
          Gradient(colors: [p.flame.opacity(0.46), p.core.opacity(0.25), p.ice.opacity(0.63)]),
          startPoint: at(0.21, 0), endPoint: at(0.84, 1)), lineWidth: hair * 1.1)
    }
  }
  func sound() {
    for i in 0...47 {
      let f = Double(i) / 47
      let shape = path(
        (0...122).map { j in
          let x = Double(j) / 122
          let a = sin(x * 12 + f * 5 - t)
          let b = cos(x * 6 - t * 1.3)
          let y = 0.73 + 0.11 * a * b + 0.17 * (f - 0.5) + beat * 0.073 * a
          return at(x, y)
        })
      stroke(shape, i < 24 ? p.ice : p.flame, 0.25 + 0.47 * f, 1.12)
    }
    glow(at(swell, 0.77), 0.42, p.core, 0.42)
  }
  func print() {
    let c = at(0.24, 0.48)
    for i in 1...65 {
      let r = Double(i) * 0.012
      let width = 0.022 * sin(7 * r - t * 1.3)
      let shape = oval(off(c, width, 0), r + 0.08, r, angle: -0.38)
      stroke(shape, p.core, 0.59 + 0.32 * width, 1.5)
    }
    for (x, y, r) in [(0.16, 0.49, 0.135), (0.28, 0.29, 0.069), (0.27, 0.56, 0.044)] {
      let center = at(x, y)
      glow(off(center, 0.04, 0.05), r * 1.65, p.ice, 0.68)
      ball(center, r, p.flame, p.ice)
    }
  }
  func balance() {
    let joint = at(0.76, 0.29)
    line(at(0.76, 0), joint, p.flame, 1, 2)
    let left = polar(joint, -0.33, (0.12 + opening * 0.31) * cos(t))
    let right = polar(joint, 0.32, (0.12 + opening * 0.31) * cos(t))
    line(left, right, p.flame, 1, 2)
    for (i, point) in [left, right].enumerated() {
      let c = off(point, 0, 0.25 + 0.09 * Double(i))
      line(point, c, p.flame, 1, 1.6)
      if i == 0 {
        fill(oval(c, 0.12), p.ice)
        line(c, off(c, 0, 0.26), p.flame)
        fill(oval(off(c, 0, 0.26), 0.072, 0.048, angle: sin(t)), p.core)
      } else {
        let a = sin(t * 0.63) * 0.36
        line(polar(c, 0.17, a), polar(c, -0.22, a), p.flame, 1, 2)
        for sign in [-1.0, 1.0] {
          fill(
            oval(polar(c, 0.18 * sign, a), 0.11, 0.055, angle: a + sign * 0.36),
            sign < 0 ? p.flame : p.core)
        }
      }
    }
  }
  func dots() {
    for i in 0..<34 {
      let x = Double(i) / 33
      for j in 0..<18 {
        let y = Double(j) / 17
        let r = hypot(x - 0.33 - 0.18 * sin(t), y - 0.48)
        let v = 0.5 + 0.5 * cos(r * 22 - t * 1.46 + sin(x * 8 + t))
        let radius = 0.002 + 0.022 * pow(v, 2)
        let position = at(x, y)
        fill(
          oval(position, radius, 0.37 * radius, angle: 2 * y + t), v > 0.91 ? p.ice : p.flame,
          0.23 + v * 0.48)
      }
    }
  }
  func grid() {
    glow(at(0.39, 0.65), 0.56, p.core, 0.54)
    func point(_ x: Double, _ z: Double) -> CGPoint {
      let r = pow(z, 2)
      let dist = hypot(x, r - 0.3)
      let y = 0.57 + 0.58 * r + 0.061 * cos(dist * 14 - t * 1.8) * sin(z * 3.9)
      return at(0.5 + x * (0.32 + 1.4 * r), y)
    }
    for i in 0...45 {
      let x = Double(i) / 45
      stroke(path((0...45).map { point((x - 0.5) * 3.4, Double($0) / 45) }), p.flame, 0.48)
      stroke(
        path((0...84).map { point((Double($0) / 84 - 0.5) * 3.4, x) }),
        i % 6 == 0 ? p.ice : p.flame, 0.52)
    }
  }
  func dust() {
    glow(at(0.76, 0.41), 0.57, p.core, 0.61)
    for i in 0..<780 {
      let u = frac(rnd(i) + t * 0.065)
      let y = 0.55 + 0.28 * cos(u * 6.2 + t * 0.69) + (rnd(i + 731) - 0.5) * 0.43
      let c = at(u, y)
      let r = pow(rnd(i + 341), 4)
      let l = 0.003 + 0.031 * r
      let slope = -0.65 * sin(u * 6.2 + t * 0.69)
      line(c, off(c, l, l * slope), r > 0.66 ? p.ice : p.flame, 0.31 + 0.62 * r, 0.9 + 1.4 * r)
    }
  }
  func scan() {
    for i in 0..<49 {
      let x = Double(i) / 48
      let u = cos(x * 13 + t * 1.42) * 0.24 + 0.17 * sin(x * 4 - t)
      let center = 0.5 + u
      let bar = rect(x, 0, 0.014 + 0.004 * cos(x * 14 + t), 1)
      grad(
        bar, [.clear, p.core, p.flame, p.ice, .clear], at(x, center - 0.63),
        at(x, center + 0.21 + beat * 0.11))
    }
  }
  func spiral() {
    let c = at(0.24 + 0.042 * cos(t * 0.54), 0.49)
    glow(c, 0.63, p.core, 0.82)
    glow(c, 0.12 + beat * 0.03, p.ice, 0.8)
    for i in 0..<920 {
      let r = 0.61 * rnd(i)
      let angle = Double(i % 3) * tau / 3 + 9 * r + t * 0.37 + rnd(i + 382) * 0.96
      let center = off(c, r * cos(angle), r * sin(angle) * 0.67 - r * cos(angle) * 0.42)
      let size = rnd(i + 12)
      fill(
        oval(center, 0.0008 + size * size * 0.004), i % 5 == 0 ? p.ice : p.flame, 0.41 + 0.57 * size
      )
    }
    speckle(130, p.pearl)
  }
  func pendulum() {
    glow(at(0.77, 0.47), 0.59, p.core, 0.86)
    for i in 0..<24 {
      let u = Double(i) / 23
      let root = at(0.67 + u * 0.19, -0.13)
      let a = 1.57 + 0.41 * sin(t * 1.72 + u * 5.1)
      let point = polar(root, 0.36 + u * 0.74, a)
      line(root, point, p.ice, 0.45)
      ball(point, 0.017 + 0.023 * u, p.ice, p.flame)
      fill(oval(off(point, -0.009, -0.012), 0.003), p.pearl)
    }
  }

}
