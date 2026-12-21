import CoreText
import SwiftUI

/// The same variable face and mark in the player, icons and offline renders.
@MainActor private let baseFace: CTFont = {
  let name = "Manrope-ExtraLight" as CFString
  let url =
    Bundle.main.url(forResource: "Manrope", withExtension: "ttf", subdirectory: "Type")
    ?? URL(filePath: "Apps/Type/Manrope.ttf")
  CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
  return CTFontCreateWithName(name, 1, nil)
}()

@MainActor func displayFace(_ size: CGFloat, _ weight: Int = 470) -> Font {
  let variation = [0x7767_6874: weight] as CFDictionary  // wght
  let descriptor = CTFontDescriptorCreateWithAttributes(
    [kCTFontVariationAttribute: variation] as CFDictionary)
  return Font(CTFontCreateCopyWithAttributes(baseFace, size, nil, descriptor))
}

/// Three cut waves share a circular silhouette and a sliver of negative space.
struct AksaraMark: View {
  var body: some View {
    Canvas { ctx, size in
      let side = min(size.width, size.height)
      ctx.translateBy(x: size.width / 2, y: size.height / 2)
      ctx.scaleBy(x: side / 100, y: side / 100)
      ctx.rotate(by: .degrees(-24))
      let disc = Path(ellipseIn: CGRect(x: -46, y: -46, width: 92, height: 92))
      ctx.clip(to: disc)
      let palettes: [[Color]] = [
        [
          .init(red: 0.08, green: 0.56, blue: 0.63), .init(red: 0.26, green: 0.96, blue: 0.83),
          .init(red: 0.92, green: 1, blue: 0.84), .init(red: 1, green: 0.73, blue: 0.36),
        ],
        [
          .init(red: 0.45, green: 1, blue: 0.94), .init(red: 0.16, green: 0.65, blue: 0.91),
          .init(red: 0.67, green: 0.58, blue: 1), .init(red: 1, green: 0.8, blue: 0.68),
        ],
        [
          .init(red: 0.34, green: 0.20, blue: 0.60), .init(red: 0.79, green: 0.36, blue: 0.85),
          .init(red: 1, green: 0.47, blue: 0.46), .init(red: 1, green: 0.82, blue: 0.38),
        ],
      ]
      func curve(_ j: Int, _ x: Double) -> Double {
        if j == 0 { return -51 }
        if j == 3 { return 51 }
        return (j == 1 ? -14 : 14) + 12 * sin(x * 0.075 + (j == 1 ? 0.45 : -0.45))
      }
      for k in 0..<3 {
        let hue = Gradient(colors: palettes[k])
        var top = [CGPoint]()
        var base = [CGPoint]()
        for i in -52...52 {
          let x = Double(i)
          top.append(CGPoint(x: x, y: curve(k, x) + 2.55))
          base.append(CGPoint(x: x, y: curve(k + 1, x) - 2.55))
        }
        var field = Path()
        field.addLines(top + base.reversed())
        field.closeSubpath()
        ctx.fill(
          field,
          with: .linearGradient(
            hue, startPoint: CGPoint(x: -46, y: 18), endPoint: CGPoint(x: 42, y: -18)))
        var layer = ctx
        layer.clip(to: field)
        layer.fill(
          disc,
          with: .radialGradient(
            Gradient(colors: [.black.opacity(0.44), .clear]),
            center: CGPoint(x: k == 1 ? -21 : 21, y: Double(k - 1) * 31 + 12), startRadius: 0,
            endRadius: 32))
        for i in 0...24 {
          let t = Double(i) / 25
          var path = Path()
          path.addLines(zip(top, base).map { CGPoint(x: $0.x, y: $0.y * (1 - t) + $1.y * t) })
          layer.stroke(
            path, with: .color(.white.opacity(i == 0 ? 0.84 : 0.2 * pow(1 - t, 2))),
            lineWidth: i == 0 ? 1.9 : 0.44)
        }
      }
    }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
  }
}

struct BrandBase: View {
  var body: some View {
    GeometryReader { box in
      ZStack {
        Color(red: 0.012, green: 0.037, blue: 0.056)
        RadialGradient(
          colors: [Color(red: 0.02, green: 0.33, blue: 0.34), .clear],
          center: UnitPoint(x: 0.14, y: -0.05), startRadius: 0, endRadius: box.size.height * 0.98)
        RadialGradient(
          colors: [Color(red: 0.06, green: 0.14, blue: 0.32), .clear],
          center: UnitPoint(x: 0.93, y: 1.08), startRadius: 0, endRadius: box.size.height * 0.76)
      }
    }
  }
}
