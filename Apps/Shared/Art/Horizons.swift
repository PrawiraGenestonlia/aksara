import SwiftUI

extension StudioCanvas {

  func solstice() {
    let c = at(0.74 + 0.035 * sin(t), 0.5 + 0.1 * cos(t * 0.48))
    grad(frame, [p.ground, p.core, p.flame], at(0.3, 0.1), at(0.9, 1.3))
    glow(c, 0.72, p.flame, 0.48)
    let r = 0.32 + 0.02 * beat
    grad(oval(c, r), [p.ice, p.flame, p.core], off(c, 0, -r), off(c, 0, r))
    for i in 0..<32 {
      let u = Double(i) / 31
      fill(
        rect(0, 0.53 + u * 0.43 + 0.009 * sin(t + u * 4), 1, 0.001 + 0.013 * u), p.ground, 0.8 * u)
    }
    grad(frame, [.clear, p.ground], at(0, 0.64), at(0, 1))
  }

  func twin() {
    let c = at(0.5, 0.49)
    glow(c, 1.2, p.core, 0.8)
    for sign in [-1.0, 1.0] {
      let center = polar(c, 0.31 + 0.06 * swell, t * 0.27 + (sign < 0 ? .pi : 0))
      let r = 0.4 + 0.024 * beat
      let tint = sign < 0 ? p.flame : p.ice
      var light = ctx
      light.blendMode = .screen
      light.fill(
        oval(center, r),
        with: .radialGradient(
          Gradient(colors: [.clear, tint.opacity(0.15), tint.opacity(0.75)]), center: c,
          startRadius: 0, endRadius: m * 0.75))
      stroke(oval(center, r), tint, 0.68)
      for i in 1...6 { stroke(oval(center, r + 0.012 * Double(i)), tint, 0.22) }
    }
  }

  func saturn() {
    speckle(185, p.pearl)
    let c = at(0.22, 0.45 + 0.08 * sin(t * 0.48))
    let slope = -0.5 + 0.18 * sin(t * 0.59)
    glow(c, 0.76, p.core, 0.57)
    func rings(_ front: Bool) {
      for i in 0..<64 {
        let u = Double(i) / 64
        if (0.67...0.74).contains(u) { continue }
        let r = 0.31 + 0.24 * u
        let path = path(
          (0...48).map { n in
            let a = Double(n) * Double.pi / 48 + (front ? 0 : .pi)
            let x = r * cos(a)
            let y = r * 0.27 * sin(a)
            return off(c, x * cos(slope) - y * sin(slope), x * sin(slope) + y * cos(slope))
          })
        stroke(path, i % 4 == 0 ? p.ice : p.flame, 0.12 + 0.46 * pow(cos(u * 9 + t), 2), 1.38)
      }
    }
    rings(false)
    ball(c, 0.255, p.flame, p.ground)
    rings(true)
    let moon = polar(c, 0.42, t * 0.6)
    ball(moon, 0.024 + 0.004 * beat, p.ice, p.core)
  }

  func phases() {
    grad(frame, [p.core, p.ground], at(0.0, -0.22), at(0.8, 0.9))
    speckle(90, p.ice)
    let n = w > h ? 9 : 5
    for i in 0..<n {
      let v = (Double(i) + 0.5) / Double(n)
      let c = at(v, 0.73 + 0.035 * cos(t + v * tau))
      let r = 0.065 + 0.017 * beat
      let offset = 2 * r * sin(t * 0.51 + v * 3.8)
      let disc = oval(c, r)
      fill(disc, p.core, 0.35)
      var mask = ctx
      mask.clip(to: disc)
      mask.fill(disc, with: .color(p.ice))
      mask.fill(oval(off(c, offset, 0), r), with: .color(p.ground))
      stroke(disc, p.ice, 0.47)
      line(off(c, 0, 0.11), off(c, 0, 0.13), p.ice, 0.6)
    }
  }

  func constellation() {
    let c = at(0.7 + 0.04 * sin(t * 0.5), 0.52)
    glow(c, 0.85, p.core, 0.65)
    speckle(215, p.pearl)
    for i in 1...6 { stroke(oval(c, Double(i) * 0.09), p.ice, 0.3) }
    for i in 0..<120 {
      let a = t * 0.11 + Double(i) * tau / 120
      line(polar(c, 0.554, a), polar(c, i % 5 == 0 ? 0.584 : 0.562, a), p.ice, 0.65)
    }
    var last = c
    for i in 0..<16 {
      let star = polar(c, 0.08 + 0.42 * rnd(i), rnd(i + 234) * tau + t * 0.11)
      line(last, star, p.ice, 0.55)
      glow(star, 0.044 + beat * 0.016, p.ice, 0.57)
      fill(oval(star, 0.004 + rnd(i + 8) * 0.004), p.pearl)
      last = star
    }
  }

  func meteor() {
    grad(frame, [p.core, p.ground, p.core.opacity(0.46)], at(0.92, 0), at(0.2, 1))
    speckle(150, p.pearl)
    for i in 0..<31 {
      let k = Double(i)
      let u = frac(rnd(i) + t * (0.07 + 0.1 * rnd(i + 24)))
      let end = at(rnd(i + 312) * 1.42 - 0.11 - u * 0.53, 1.62 * u - 0.26)
      let start = off(end, 0.25, -0.43)
      let tint = i.isMultiple(of: 3) ? p.flame : p.ice
      let a = 0.36 + 0.62 * rnd(i + 21)
      ctx.stroke(
        path([start, end]),
        with: .linearGradient(
          Gradient(colors: [.clear, tint.opacity(a)]), startPoint: start, endPoint: end),
        lineWidth: hair * (0.6 + pow(sin(k), 6) * 3))
      glow(end, 0.023 + beat * 0.018, tint, a)
    }
  }

  func ridge(_ u: Double, _ k: Double) -> Double {
    0.072 * cos(u * 6 + k) + 0.04 * sin(u * 14 + k) + 0.014 * sin(u * 53 - k) + 0.005
      * cos(u * 132 + k * 6) + 0.003 * sin(u * 381 - k)
  }

  func mountain() {
    grad(frame, [p.ground, p.core, p.ice], at(0, 0), at(0.17, 0.81))
    let sun = at(0.26 + 0.045 * sin(t * 0.42), 0.54)
    glow(sun, 0.51, p.ice, 0.52)
    fill(oval(sun, 0.115 + beat * 0.008), p.ice)
    for i in 0..<7 {
      let k = Double(i)
      let baseline = 0.57 + k * 0.071
      let points = (0...165).map { n in
        let x = Double(n) / 165
        let y = baseline + ridge(x + 0.037 * sin(t * 0.51 + k), k * 21.3)
        return at(x, y)
      }
      let silhouette = path(points + [at(1, 1.3), at(0, 1.3)], closed: true)
      grad(silhouette, [p.core, p.ground], at(0, 0.42), at(0, 1.08))
      grad(
        silhouette, [.clear, p.ice.opacity(0.41 - k * 0.064)], at(0, baseline - 0.06),
        at(0, baseline + 0.1))
    }
  }

  func sea() {
    let x = 0.74 + 0.046 * cos(t * 0.41)
    grad(frame, [p.ground, p.core, p.flame], at(0, 0), at(0, 0.77))
    let c = at(x, 0.38 + 0.06 * sin(t * 0.6))
    glow(c, 0.44, p.flame, 0.53)
    fill(oval(c, 0.116), p.ice)
    grad(rect(0, 0.63, 1, 0.37), [p.core, p.ground], at(0, 0.63), at(0, 1))
    for i in 0..<288 {
      let f = rnd(i)
      let y = 0.63 + 0.39 * f * f
      let wave = sin(t * 2.2 + Double(i) * 4)
      let pos = at(x + (rnd(i + 510) - 0.5) * (0.17 + f * 0.26) + wave * 0.02, y)
      let l = (0.003 + rnd(i + 42) * 0.043) * (1 + beat * 0.22)
      line(
        off(pos, -l, 0), off(pos, l, 0), i % 3 == 0 ? p.flame : p.ice, 0.12 + 0.49 * abs(wave),
        0.6 + f * 1.5)
    }
  }

  func sands() {
    grad(frame, [p.ground, p.core, p.flame], at(0.7, 0), at(0.2, 1))
    for i in 0...5 {
      let k = Double(i)
      let center = 0.23 + 0.19 * cos(t * 0.41 + k)
      let y = 0.33 + 0.14 * k
      var shape = Path()
      shape.move(to: at(-0.1, y + 0.16))
      shape.addCurve(to: at(center, y), control1: at(0, y + 0.07), control2: at(center - 0.02, y))
      shape.addCurve(
        to: at(1.05, y + 0.22), control1: at(center + 0.17, y),
        control2: at(0.56, y + 0.38 + 0.04 * sin(t + k)))
      shape.addLine(to: at(1.05, 1.3))
      shape.addLine(to: at(-0.1, 1.3))
      shape.closeSubpath()
      grad(
        shape, [p.ice, p.flame, p.core, p.ground], at(center - 0.18, y - 0.12),
        at(center + 0.14, y + 0.27))
      let shade = path([at(center, y), at(center - 0.28, 1.2), at(-0.1, 1.2), at(-0.1, y + 0.17)])
      var layer = ctx
      layer.clip(to: shape)
      layer.fill(shade, with: .color(p.ground.opacity(0.4)))
    }
  }

  func forest() {
    grad(frame, [p.ground, p.core, p.ice, p.core], at(0, 0), at(0.2, 1.24))
    glow(at(0.7, 0.51), 0.44, p.ice, 0.34)
    for n in 0..<56 {
      let x = rnd(n)
      let k = Double(n) / 56
      let height = 0.26 + (0.28 + 0.67 * abs(x - 0.5)) * rnd(n + 11)
      let tilt = 0.017 * sin(t * 0.85 + k * 3)
      var tree = [at(x, 1.1)]
      for sign in [-1.0, 1.0] {
        for j in 0..<36 {
          let u = Double(sign < 0 ? j : 35 - j) / 35
          let r = (0.07 + 0.07 * rnd(n + j)) * pow(1 - u, 0.85) * height
          tree.append(at(x + tilt * u + sign * r * m / w, 1.1 - height * u))
        }
      }
      fill(path(tree), p.ground, 0.37 + 0.61 * k)
    }
    for i in 0..<21 {
      glow(
        at(
          rnd(i) + 0.035 * cos(t + Double(i)),
          0.64 + 0.4 * rnd(i + 41) + 0.037 * sin(t * 1.5 + Double(i))), 0.012, p.ice, 0.86)
    }
  }

  func skyline() {
    grad(frame, [p.ground, p.core, p.flame], at(0, 0), at(0, 0.94))
    glow(at(0.7, 0.76), 0.49, p.flame, 0.54)
    for i in 0..<35 {
      let x = frac(rnd(i) - t * (i < 18 ? 0.008 : 0.021)) * 1.17 - 0.14
      let y = 0.56 + rnd(i + 36) * 0.36 + (i > 17 ? 0.07 : 0)
      let b = 0.025 + rnd(i + 55) * 0.105
      fill(rect(x, y, b, 0.5), p.ground, i > 17 ? 1 : 0.69)
      if i % 5 == 0 { line(at(x + b * 0.5, y - 0.07), at(x + b * 0.5, y), p.ground, 0.9, 1.6) }
      for j in 0..<24 where rnd(i * 51 + j) > 0.51 {
        fill(
          rect(
            x + 0.006 + Double(j % 3) * b * 0.29, y + 0.015 + Double(j / 3) * 0.018, b * 0.12, 0.005
          ), j % 3 == 0 ? p.ice : p.flame, 0.83)
      }
    }
    for i in 0...3 {
      let x = 1.4 * frac(t * 0.6 + Double(i) * 0.22) - 0.25
      line(at(x, 0.91), at(x + 0.19, 0.91), p.ice, 0.65, 2)
    }
  }

  func birds() {
    grad(frame, [p.ground, p.core], at(0.46, 0.2), at(0, 1.25))
    fill(oval(at(0.215, 0.49), 0.26 + 0.01 * beat), p.flame)
    for i in 0..<29 {
      let x = frac(rnd(i) + t * 0.043) * 1.24 - 0.12
      let y = 0.21 + 0.29 * rnd(i + 29) + 0.13 * cos(4 * x + t * 0.61)
      let c = at(x, y)
      let r = 0.008 + 0.036 * pow(rnd(i + 45), 3)
      let tip = sin(Double(i) + t * 3.5) * r * 0.48
      var wing = Path()
      wing.move(to: off(c, -r, tip))
      wing.addQuadCurve(to: c, control: off(c, -r * 0.31, -r * 0.38))
      wing.addQuadCurve(to: off(c, r, tip), control: off(c, r * 0.31, -r * 0.38))
      stroke(wing, p.ice, 0.92, 1.1 + r * 34)
    }
  }

}
