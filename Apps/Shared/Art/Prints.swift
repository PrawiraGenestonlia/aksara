import SwiftUI

extension StudioCanvas {

  func arch(_ x: Double, _ y: Double, _ r: Double) -> Path {
    let c = at(x, y)
    var arch = Path()
    arch.move(to: CGPoint(x: c.x - m * r, y: h * 1.2))
    arch.addArc(
      center: c, radius: m * r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false
    )
    arch.addLine(to: CGPoint(x: c.x + m * r, y: h * 1.2))
    return arch
  }
  func arcade() {
    let center = 0.72 + 0.05 * sin(t * 0.64)
    for i in 0..<9 {
      let k = Double(i)
      let r = 0.66 * pow(0.798, k)
      let arch = arch(center - 0.013 * (8 - k), 0.62 + 0.026 * cos(t + k * 0.5), r)
      grad(
        arch, [p.ice, p.flame, p.core, p.ground], at(center - r * 0.58, 0.2),
        at(center + r * 0.48, 0.56))
      stroke(arch, p.ice, 0.28, 1.5)
    }
    glow(at(center, 0.78), 0.28, p.ice, 0.72)
    grad(frame, [.clear, p.ground], at(0, 0.77), at(0, 1.04))
  }
  func tower() {
    glow(at(0.26, 0.48), 0.83, p.core)
    for i in 0..<8 {
      let k = Double(i)
      let x = -0.11 + 0.105 * k
      let y = 0.35 + 0.27 * cos(k * 0.59 + t * 0.4)
      let a = at(x, y)
      let b = at(x + 0.13, y + 0.18)
      let c = at(x + 0.22, y + 0.09)
      grad(path([a, b, at(x + 0.13, 1), at(x, 1)]), [p.flame, p.core, p.ground], a, at(x, 1))
      grad(path([b, c, at(x + 0.22, 1), at(x + 0.13, 1)]), [p.ground, p.core], b, at(x + 0.36, y))
      fill(path([a, b, c, at(x + 0.09, y - 0.081)]), p.ice, 0.71 + 0.26 * beat)
    }
  }
  func blind() {
    glow(at(0.59, 0.46), 1.04, p.flame)
    var sun = ctx
    sun.addFilter(.blur(radius: m * 0.012))
    for i in -6...11 {
      let y = Double(i) * 0.135 + 0.087 * cos(t * 0.53)
      let rise = 0.33 + 0.1 * sin(t * 0.29)
      let depth = 0.055 + 0.016 * swell
      let beam = path([at(0, y), at(1, y - rise), at(1, y - rise + depth), at(0, y + depth)])
      sun.fill(
        beam,
        with: .linearGradient(
          Gradient(colors: [.clear, p.ice.opacity(0.8), p.flame.opacity(0.41)]),
          startPoint: at(0, 0), endPoint: at(0.94, 0)))
    }
    fill(rect(0.76, 0, 0.034, 1), p.ground, 0.64)
    speckle(120, p.ice)
  }
  func stairs() {
    grad(frame, [p.ground, p.core, p.ice], at(0, 0), at(0.72, 1.2))
    let c = at(0.76, 0.27)
    glow(c, 0.3, p.ice, 0.46)
    fill(oval(c, 0.078), p.ice)
    for i in 0..<16 {
      let k = Double(i)
      let x = 0.97 - k * 0.057
      let y = 0.34 + k * 0.051 + 0.024 * cos(t + k * 0.47)
      let a = at(x, y)
      let b = at(x - 0.31, y + 0.19)
      grad(
        path([a, b, at(x - 0.31, 1.25), at(x, 1.25)]), [p.flame, p.core, p.ground], b,
        at(x, y + 0.03))
      fill(path([a, b, at(x - 0.22, y + 0.25), at(x + 0.09, y + 0.06)]), p.ice, 0.66)
    }
  }
  func window() {
    let x = 0.73 + 0.024 * cos(t)
    glow(at(x, 0.6), 0.61, p.core)
    for i in 0..<5 {
      let k = Double(i) - 2
      let y = 0.2 + 0.055 * k * k + 0.037 * sin(t + k)
      let u = x + 0.056 * k
      let aperture = rect(u - 0.024, y, 0.048, 0.75 - y)
      grad(aperture, [p.core, p.flame, p.ice], at(u, y), at(u, 0.76))
      let f = 0.23 + 0.18 * sin(t * 0.51)
      grad(
        path([at(u - 0.024, 0.75), at(u + 0.024, 0.75), at(u + 0.018 - f, 1), at(u - 0.084 - f, 1)]
        ), [p.ice, p.flame.opacity(0.1)], at(0, 0.75), at(0, 1))
    }
  }
  func hall() {
    let a = 0.5 + 0.11 * cos(t * 0.49)
    let b = 0.46 + 0.08 * sin(t * 0.46)
    glow(at(a, b), 0.66, p.core, 0.41)
    for x in [0.0, 1.0] { for y in [0.0, 1.0] { line(at(a, b), at(x, y), p.flame, 0.36) } }
    for i in 0..<20 {
      let u = frac(Double(i) / 20 + t * 0.059)
      let r = pow(u, 2.2) * 1.3
      let shape = rect(a * (1 - r), b * (1 - r), r, r)
      stroke(shape, p.flame, sin(u * .pi) * 0.22, 11)
      stroke(shape, p.ice, sin(u * .pi) * 0.78, 0.6 + r * 3)
    }
  }
  func vinyl() {
    let c = at(0.83, 0.52 + 0.045 * cos(t * 0.51))
    glow(c, 1.06, p.flame, 0.83)
    ctx.fill(
      oval(c, 0.515),
      with: .conicGradient(
        Gradient(colors: [p.ground, p.core, p.ground, p.ground, p.core, p.ground]), center: c,
        angle: .radians(t * 0.89)))
    for k in 0..<116 {
      stroke(oval(c, 0.171 + Double(k) * 0.0029), p.ice, k % 14 == 0 ? 0.36 : 0.115, 0.72)
    }
    fill(oval(c, 0.156), p.flame)
    fill(oval(c, 0.027), p.ground)
    for i in 0..<6 { fill(oval(polar(c, 0.11, t + Double(i) * 0.41), 0.015), p.ice) }
  }
  func folds() {
    let c = at(0.22, 0.46)
    for i in 0..<7 {
      let k = Double(i)
      let a = t * 0.26 + k * 0.74
      let end = polar(c, 0.44 + 0.14 * sin(t + k), a)
      let other = polar(c, 0.29 + 0.12 * cos(k + t), a + 0.97)
      let joint = polar(c, 0.17, a + 0.52)
      grad(path([c, end, joint]), [p.core, p.ground], c, end)
      grad(path([joint, end, other]), [i % 2 == 0 ? p.flame : p.ice, p.core], end, other)
      line(c, end, .white, 0.68)
    }
  }
  func fan() {
    let wide = w >= h
    let c = wide ? at(0.884, 0.84) : at(0.82, 0.91)
    let span = wide ? 0.92 : 0.94
    // Silk leaves on black lacquer. The pleats collect light at their crests.
    let width = 1.05 + 1.47 * opening + 0.14 * swell
    let start = -1.87 - width * 0.47 + 0.05 * sin(t * 0.61)
    glow(c, 0.92, p.core, 0.84)
    for i in 0..<38 {
      let a = start + Double(i) * width / 38
      let b = a + width / 38
      let radius = span * (i % 2 == 0 ? 0.715 : 0.718)
      let leaf = path([c, polar(c, radius, a), polar(c, radius, b)])
      let edge = polar(c, span * 0.73, a)
      let gleam = pow(max(0, cos(a * 2.61 + t * 0.56)), 4)
      let ridge = i % 2 == 0
      grad(
        leaf, [p.ground, p.core, ridge ? p.flame : p.core, p.ice.opacity(ridge ? 0.94 : 0.54)], c,
        edge)
      fill(leaf, p.ground, ridge ? 0.16 - 0.12 * gleam : 0.43 - 0.14 * gleam)
      for r in [0.21, 0.575, 0.585, 0.689, 0.711] {
        line(
          polar(c, r * span, a), polar(c, r * span, b), p.ice, 0.25 + 0.6 * gleam,
          r < 0.3 ? 2.4 : 0.93)
      }
      line(polar(c, 0.023, a), polar(c, 0.21, a), p.ice, 0.54, 1.7)
      line(polar(c, 0.21, a), edge, ridge ? p.ice : p.ground, ridge ? 0.18 : 0.47, 0.84)
      if ridge { fill(oval(polar(c, span * 0.651, a), 0.0041), p.ice, 0.68) }
    }
    for a in [start, start + width] {
      line(c, polar(c, span * 0.728, a), p.ground, 0.92, 9.5)
      line(c, polar(c, span * 0.728, a), p.ice, 0.73, 1.45)
    }
    fill(oval(c, 0.023), p.ground)
    ball(c, 0.014, p.ice, p.core)
  }
  func tiles() {
    let tile = m / 4
    for row in -1...Int(h / tile) + 1 {
      for col in -1...Int(w / tile) + 1 {
        let c = CGPoint(x: (Double(col) + 0.5) * tile, y: (Double(row) + 0.5) * tile)
        let a = Double(col + row) * 0.61 + t * 0.67
        let tint = [p.core, p.flame, p.ice][abs(row + col * 2) % 3]
        let shape = oval(c, 0.129, 0.056 + 0.03 * sin(a), angle: a)
        if abs(c.x - w / 2) < w * 0.33 && abs(c.y - h / 2) < h * 0.2 { continue }
        fill(shape, tint, 0.92)
        fill(oval(polar(c, 0.06, a), 0.021), p.ground)
      }
    }
  }
  func collage() {
    let c = at(0.72, 0.43)
    fill(oval(c, 0.29), p.ice)
    let a = 0.14 * cos(t)
    let slab = rect(0, 0, 0.39, 0.24).applying(
      CGAffineTransform(translationX: w * 0.52, y: h * 0.69).rotated(by: -0.48 + a))
    fill(slab, p.flame)
    for i in 0..<28 {
      let x = 0.55 + Double(i) * 0.009
      line(at(x, 0.19), at(x + 0.16 + a, 0.9), p.ground, 0.9, 2)
    }
    fill(oval(at(0.15, 0.98), 0.3 + 0.03 * swell), p.core)
    fill(oval(at(0.76, 0.22), 0.052), p.ground)
  }
  func riso() {
    var g = ctx
    g.blendMode = .multiply
    for n in 0...2 {
      let k = Double(n)
      let a = k * 2.094 + t * 0.43
      let c = polar(at(0.49, 0.49), 0.194 + swell * 0.054, a)
      let tint = [p.core, p.flame, p.ice][n]
      let disc = oval(c, 0.312)
      g.fill(disc, with: .color(tint.opacity(0.55)))
      var mask = g
      mask.clip(to: disc)
      for i in -30...30 {
        let dy = Double(i) * 0.012
        let l = polar(off(c, 0, dy), 0.52, a * 0.22)
        let r = polar(off(c, 0, dy), -0.52, a * 0.22)
        mask.stroke(path([l, r]), with: .color(tint.opacity(0.7)), lineWidth: hair * 2)
      }
    }
  }

}
