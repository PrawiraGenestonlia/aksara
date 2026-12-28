import SwiftUI

let seaGlass = Color(red: 0.64, green: 0.97, blue: 0.87)

struct Veil: View {
  var body: some View {
    GeometryReader { box in
      let w = box.size.width
      let h = box.size.height
      Image("Veil", bundle: .main).resizable().scaledToFill()
        .frame(width: w, height: h, alignment: .center)
        .offset(x: w < h ? -h * 0.28 : 0)
    }.clipped().accessibilityHidden(true).allowsHitTesting(false)
  }
}

struct LibraryBackdrop: View {
  var body: some View {
    ZStack {
      Color(red: 0.015, green: 0.032, blue: 0.044)
      Veil().opacity(0.44)
        .mask(
          LinearGradient(
            colors: [.white, .white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
    }.ignoresSafeArea()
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
    #if os(tvOS)
      self.background(.black.opacity(0.42), in: shape).overlay(
        shape.stroke(.white.opacity(0.12), lineWidth: 1))
    #else
      if #available(iOS 26.0, macOS 26.0, tvOS 26.0, *) {
        self.glassEffect(.regular, in: shape)
      } else {
        self.background(.ultraThinMaterial, in: shape).overlay(
          shape.stroke(.white.opacity(0.16), lineWidth: 0.7))
      }
    #endif
  }
  func glassIcon() -> some View {
    #if os(tvOS)
      self.font(.system(size: 32, weight: .medium)).frame(width: 76, height: 76)
    #else
      self.font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).crystal(Circle())
    #endif
  }
}

extension View {
  @ViewBuilder func primaryActionStyle() -> some View {
    #if os(tvOS)
      buttonStyle(RemoteStyle(kind: .primary)).focusEffectDisabled()
    #elseif os(macOS)
      // Keep a solid fill even when AppKit de-emphasizes an inactive window.
      buttonStyle(SolidAction())
    #else
      buttonStyle(.borderedProminent).tint(ink).foregroundStyle(paper).buttonBorderShape(.capsule)
    #endif
  }
}

#if os(macOS)
  private struct SolidAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label.font(.headline)
        .padding(.horizontal, 22).frame(minHeight: 46)
        .foregroundStyle(paper).background(ink, in: Capsule())
        .contentShape(Capsule()).opacity(configuration.isPressed ? 0.78 : 1)
    }
  }
#endif
