import SwiftUI

#if os(tvOS)
  /// Keep Apple's directional navigation, draw only one highlight, with the exact shape of the target.
  struct RemoteStyle: ButtonStyle {
    enum Kind { case transport, primary, tab, track, tile }
    let kind: Kind
    func makeBody(configuration: Configuration) -> some View {
      Surface(label: configuration.label, down: configuration.isPressed, kind: kind)
    }

    private struct Surface: View {
      @Environment(\.isFocused) private var focused
      @Environment(\.accessibilityReduceMotion) private var reduce
      @Environment(\.isEnabled) private var enabled
      @AppStorage("still") private var still = false
      let label: ButtonStyleConfiguration.Label
      let down: Bool
      let kind: Kind
      private var outline: Bool { kind == .track || kind == .tile }
      private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: outline ? 20 : 1000, style: .continuous)
      }
      var body: some View {
        let active = focused && enabled
        let solid = active && !outline
        label
          .padding(
            .horizontal, kind == .primary ? 38 : kind == .tab ? 26 : kind == .transport ? 0 : 8
          )
          .padding(.vertical, kind == .primary ? 14 : outline ? 8 : 0)
          .frame(
            minWidth: kind == .transport ? 76 : nil,
            minHeight: kind == .transport ? 76 : kind == .tab ? 65 : nil
          )
          .foregroundStyle(solid ? paper : ink)
          .background(solid ? ink : kind == .primary ? ink.opacity(0.14) : .clear, in: shape)
          .overlay {
            if kind == .primary && !active { shape.strokeBorder(ink.opacity(0.32), lineWidth: 1.5) }
            if active && outline {
              shape.strokeBorder(seaGlass, lineWidth: 4)
            }
          }
          .contentShape(shape)
          .opacity(enabled ? down ? 0.75 : 1 : 0.38)
          .transaction { $0.animation = nil }
          .animation(reduce || still ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.14)) {
            $0.scaleEffect(reduce || still ? 1 : down ? 0.98 : active && !outline ? 1.04 : 1)
          }
      }
    }
  }
#endif

extension View {
  @ViewBuilder func transportStyle() -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: .transport)).focusEffectDisabled()
    #else
      self.buttonStyle(TouchDown())
    #endif
  }
  @ViewBuilder func outlineStyle(tile: Bool = false) -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: tile ? .tile : .track)).focusEffectDisabled()
    #elseif os(macOS)
      self.buttonStyle(HoverStyle())
    #else
      self.buttonStyle(TouchDown())
    #endif
  }
  @ViewBuilder func tabStyle() -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: .tab)).focusEffectDisabled()
    #elseif os(macOS)
      self.buttonStyle(HoverStyle())
    #else
      self.buttonStyle(TouchDown())
    #endif
  }
}
#if os(macOS)
  private struct HoverStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      HoverSurface(pressed: configuration.isPressed, label: configuration.label)
    }
    private struct HoverSurface: View {
      let pressed: Bool
      let label: ButtonStyleConfiguration.Label
      @State private var hovering = false
      @Environment(\.accessibilityReduceMotion) private var reduce
      var body: some View {
        label.background {
          RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(hovering ? 0.09 : 0)).padding(
            -5)
        }.contentShape(Rectangle()).onHover { hovering = $0 }.opacity(pressed ? 0.72 : 1)
          .animation(reduce ? nil : .easeOut(duration: 0.14), value: hovering)
      }
    }
  }
#endif
