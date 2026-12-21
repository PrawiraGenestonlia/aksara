import SwiftUI

extension StudioCanvas {

  func leaf(
    _ c: CGPoint, _ length: Double, _ width: Double, _ angle: Double, _ a: Color, _ b: Color,
    _ opacity: Double = 1
  ) {
    let tip = polar(c, length, angle)
    let mid = polar(c, length * 0.51, angle)
    let upper = polar(mid, width, angle + 1.57)
    let lower = polar(mid, -width, angle + 1.57)
    var petal = Path()
    petal.move(to: c)
    petal.addCurve(to: tip, control1: mid, control2: upper)
    petal.addCurve(to: c, control1: lower, control2: lower)
    grad(petal, [a.opacity(opacity), b.opacity(opacity)], c, tip)
    stroke(petal, b, opacity * 0.34, 0.62)
  }
  func bloom() {
    let c = at(0.8, 0.54)
    glow(c, 0.81, p.core, 0.69)
    for i in (0..<79).reversed() {
      let k = Double(i)
      let u = k / 79
      let theta = k * 2.39996 + t * 0.21 + u * 0.34 * sin(t)
      let r = (0.095 + u * 0.47) * (1 + 0.08 * sin(t + theta * 2) + 0.064 * beat)
      leaf(c, r, r * 0.49, theta, p.ground, i < 8 ? p.ice : p.flame, 0.64 + 0.29 * sin(k))
    }
    for n in 0..<46 {
      fill(oval(polar(c, 0.064 * rnd(n), Double(n) * 2.4 + t * 0.26), 0.0038), p.ice)
    }
  }
  func seeds() {
    let c = at(0.2 + 0.04 * cos(t * 0.64), 0.43)
    glow(c, 0.8, p.core)
    line(c, at(0.29, 1), p.flame, 0.59, 2.1)
    for i in 0..<147 {
      let k = Double(i)
      let theta = k * 2.4 + t * 0.09
      let r = sqrt(rnd(i)) * 0.277
      var root = c
      if i < 22 {
        let distance = frac(t * 0.045 + rnd(i + 16))
        root = at(0.24 + distance, 0.41 + 0.22 * cos(t + k) - distance * 0.31)
      }
      let point = polar(root, i < 22 ? 0.042 : r, theta)
      line(root, point, p.ice, 0.32)
      for j in -3...3 { line(point, polar(point, 0.016, theta + Double(j) * 0.52), p.ice, 0.62) }
      fill(oval(point, 0.0027 + 0.002 * beat), p.pearl)
    }
  }
  func branch() {
    let base = at(1.1, 0.87)
    let tip = at(0.39, 0.06 + 0.02 * sin(t))
    var branch = Path()
    branch.move(to: base)
    branch.addCurve(to: tip, control1: at(0.86, 0.74), control2: at(0.8, 0.27))
    stroke(branch, p.ice, 0.94, 6)
    for n in 0..<25 {
      let f = 0.08 + 0.91 * rnd(n)
      let pos = branch.trimmedPath(from: 0, to: f).currentPoint ?? tip
      let flower = polar(pos, 0.042 + 0.124 * rnd(n + 31), Double(n) * 2.44 + sin(t) * 0.08)
      line(pos, flower, p.ice, 0.81, 1.4)
      for i in 0..<5 {
        let r = 0.019 + 0.033 * rnd(n + 11) + 0.021 * opening + 0.006 * beat
        leaf(flower, r, r * 0.75, Double(i) * tau / 5 + t * 0.11 + Double(n), p.flame, p.core, 0.97)
      }
      fill(oval(flower, 0.006), p.ice)
    }
    for i in 0...17 {
      let x = 0.39 + 0.58 * rnd(i) + 0.09 * cos(t + Double(i))
      let y = frac(rnd(i + 23) + 0.09 * t)
      fill(oval(at(x, y), 0.012, 0.006, angle: Double(i) + t * 1.2), p.flame, 0.7)
    }
  }
  func jelly() {
    grad(frame, [p.core, p.ground], at(0.82, -0.28), at(0.3, 0.8))
    speckle(142, p.flame)
    for i in 0..<4 {
      let k = Double(i)
      let c = at(
        [0.91, 0.16, 0.55, 0.75][i] + 0.065 * sin(t * 0.7 + k),
        [0.18, 0.67, 0.05, 0.38][i] + 0.084 * sin(t + k))
      let r = [0.083, 0.083, 0.048, 0.217][i] * (1 + 0.09 * sin(t * 2 + k) + beat * 0.08)
      glow(c, 2 * r, p.flame, 0.32)
      for n in 0..<22 {
        let z = Double(n)
        let end = off(c, r * (0.7 * sin(z) - 0.61 * cos(t + z * 0.13)), r * (1 + 2 * rnd(n)))
        var thread = Path()
        thread.move(to: off(c, r * 0.73 * sin(z), 0))
        thread.addCurve(
          to: end, control1: off(c, r * cos(t + z), r), control2: off(end, r * sin(t + z), -r))
        stroke(thread, n % 3 == 0 ? p.ice : p.flame, 0.45)
      }
      for n in 0...27 {
        let u = Double(n) / 27
        let bell = oval(off(c, 0, -r * 0.72 * u), r * sqrt(1 - u * u), r * 0.21)
        fill(bell, p.flame, 0.041)
        stroke(bell, p.ice, 0.51 - 0.4 * u)
      }
    }
  }
  func frond() {
    glow(at(0.52, 0.51), 0.81, p.core)
    for j in 0..<5 {
      let angle = Double(j) * 1.257 + 0.16 + 0.11 * sin(t * 0.23 + Double(j))
      let c = polar(at(0.5, 0.5), 0.98 + 0.13 * opening, angle)
      for i in 0..<21 {
        let u = Double(i) * 0.05
        let theta = angle + Double.pi + 0.23 * u * sin(t * 0.7 + Double(j))
        let root = polar(c, u * 0.67, theta)
        for sign in [-1.0, 1.0] {
          leaf(
            root, 0.31 * (1 - u * 0.77), 0.049 - 0.026 * u, theta + sign * (1.12 - 0.53 * u),
            p.ground, i % 6 == 0 ? p.ice : p.flame, 0.75)
        }
      }
    }
  }
  func lotus() {
    grad(frame, [p.ground, p.core], at(0, 0), at(0.45, 1.38))
    for i in 0..<17 {
      let c = at(rnd(i) * 0.5, 0.11 + 0.9 * rnd(i + 32) + 0.026 * cos(t + Double(i)))
      let r = 0.044 + 0.12 * rnd(i + 6)
      for j in 0...2 {
        stroke(
          oval(c, r * 1.6 + 0.077 * frac(t * 0.41 + Double(j) / 3), r * 0.58 + 0.03 * Double(j)),
          p.flame, 0.23)
      }
      grad(
        oval(c, r, 0.41 * r, angle: -0.13), [p.flame, p.core], off(c, 0, -r * 0.42),
        off(c, 0, r * 0.3))
      if i % 3 == 0 {
        for k in -4...4 {
          leaf(c, r * 0.72, r * 0.32, -1.57 + Double(k) * 0.34 + 0.081 * sin(t), p.core, p.ice)
        }
      }
    }
  }

  func prism() {
    let c = at(0.26, 0.52 + 0.054 * cos(t))
    let a = t * 0.22
    let tri = path((0...2).map { polar(c, 0.286, a + Double($0) * tau / 3) }, closed: true)
    line(at(0, 0.74), c, p.pearl, 0.87, 1.9)
    for i in 0...67 {
      let u = Double(i) / 67
      let color = Color(hue: 0.72 * u, saturation: 0.76, brightness: 1)
      line(c, at(1, 0.16 + u * (0.34 + 0.24 * swell)), color, 0.54, 2.7)
    }
    grad(
      tri, [p.ice.opacity(0.76), p.core.opacity(0.83), p.flame.opacity(0.68)], polar(c, 0.28, a),
      polar(c, -0.22, a))
    stroke(tri, p.pearl, 0.93, 1.42)
    glow(c, 0.16 + 0.06 * beat, p.pearl, 0.47)
  }
  func glass() {
    glow(at(0.88, 0.7), 0.68, p.core)
    for i in 0..<9 {
      let k = Double(i)
      let c = at(0.53 + 0.52 * sin(k * 2.38 + t * 0.18), 0.52 + 0.43 * cos(k * 1.42 + t * 0.38))
      let r = 0.036 + 0.23 * pow(rnd(i), 2) + 0.014 * beat
      let film = oval(c, r)
      ctx.fill(
        film,
        with: .radialGradient(
          Gradient(stops: [
            .init(color: .clear, location: 0), .init(color: p.core.opacity(0.07), location: 0.68),
            .init(color: p.flame.opacity(0.4), location: 0.96), .init(color: p.ice, location: 1),
          ]), center: c, startRadius: 0, endRadius: r * m))
      ctx.stroke(
        film,
        with: .conicGradient(
          Gradient(colors: [p.pearl, p.flame, .clear, p.ice, p.pearl]), center: c,
          angle: .radians(t + k)), lineWidth: hair * 2.3)
      fill(oval(polar(c, r * 0.83, -2.26), r * 0.21, r * 0.032, angle: -0.68), p.pearl, 0.88)
    }
  }
  func bokeh() {
    grad(frame, [p.ground, p.core], at(0.53, 0.15), at(0, 1.16))
    var lens = ctx
    lens.blendMode = .screen
    for i in 0..<53 {
      let k = Double(i)
      let c = at(frac(rnd(i) + t * 0.047) * 1.44 - 0.22, 0.55 + 0.35 * cos(k * 3.3 + t * 0.38))
      let r = 0.018 + (0.07 + 0.17 * opening) * pow(cos(t * 0.79 + k), 4)
      let hue = i % 4 == 0 ? p.ice : p.flame
      lens.fill(
        oval(c, r),
        with: .radialGradient(
          Gradient(colors: [hue.opacity(0.17), hue.opacity(0.32), hue.opacity(0.37), .clear]),
          center: c, startRadius: m * r * 0.48, endRadius: m * r))
    }
  }
  func silk() {
    for j in 0..<3 {
      let a = t + Double(j) * 1.47
      for i in 0..<85 {
        let u = Double(i) / 84
        var thread = Path()
        thread.move(to: at(-0.05, 0.5 + 0.39 * cos(a + 1.5 * u)))
        thread.addCurve(
          to: at(1.06, 0.53 + 0.34 * sin(a + u * 2.47)),
          control1: at(0.2 + u * 0.38, 0.52 + 0.73 * cos(a + u)),
          control2: at(0.69, 0.47 + 0.78 * sin(a * 0.73 + u * 2.8)))
        var light = ctx
        light.blendMode = .plusLighter
        light.opacity = 0.12 + 0.16 * pow(sin(u * 4 + t), 4) + 0.06 * beat
        light.stroke(
          thread,
          with: .linearGradient(
            Gradient(colors: [p.core, p.flame, p.ice, p.core]), startPoint: at(0, 0.35),
            endPoint: at(1, 0.62)), lineWidth: hair)
      }
    }
  }
  func lens() {
    grad(frame, [p.ground, p.core], at(0.44, 0), at(1, 1))
    for i in 0..<74 {
      let u = Double(i) / 73
      let shift = 0.062 * sin(t * 0.91 + u * 4)
      let x = 0.42 + u * 0.61
      let bottom = 0.67 + 0.39 * sin(u * 3.7 + t * 0.56)
      let strip = rect(x, 0, 0.008, 1)
      grad(
        strip, [p.ground, p.core, p.flame, p.ice, p.core, p.ground], at(x, bottom - 0.51 + shift),
        at(x, bottom + 0.19))
      line(at(x, 0), at(x, 1), p.ice, 0.18, 0.8)
    }
  }
  func mirror() {
    let c = at(0.71, 0.5)
    glow(c, 0.66, p.core, 0.73)
    for i in 0..<17 {
      let u = Double(i) / 16
      let a = t * 0.49 + u * 1.8
      let disc = oval(polar(c, 0.23, a + u * 2.8), 0.16, 0.32, angle: a)
      grad(
        disc, [.clear, p.core.opacity(0.23), p.ice.opacity(0.26)], off(c, -0.27, -0.22),
        off(c, 0.27, 0.22))
      stroke(disc, i % 2 == 0 ? p.ice : p.flame, 0.43 + 0.28 * u, 1.36)
    }
  }

}
