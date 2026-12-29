import SwiftUI

#if os(tvOS)
  /// Keep Apple's directional navigation, draw only one highlight, with the exact shape of the target.
  struct RemoteStyle: ButtonStyle {
    enum Kind { case transport, primary, tab, track, tile, row }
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
        RoundedRectangle(cornerRadius: outline ? 20 : kind == .row ? 16 : 1000, style: .continuous)
      }
      var body: some View {
        let active = focused && enabled
        let solid = active && !outline
        label
          .padding(
            .horizontal,
            kind == .primary ? 38 : kind == .tab ? 26 : kind == .transport || kind == .row ? 0 : 8
          )
          .padding(.vertical, kind == .primary ? 14 : outline ? 8 : 0)
          .frame(
            minWidth: kind == .transport ? 76 : nil,
            minHeight: kind == .transport ? 76 : kind == .tab || kind == .row ? 66 : nil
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
          .animation(reduce || still ? nil : .easeOut(duration: 0.11), value: active)
      }
    }
  }
#endif

extension View {
  @ViewBuilder func transportStyle() -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: .transport)).focusEffectDisabled()
    #else
      self.buttonStyle(GalleryButtonStyle(.toolbar))
    #endif
  }
  @ViewBuilder func outlineStyle(tile: Bool = false) -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: tile ? .tile : .track)).focusEffectDisabled()
    #else
      self.buttonStyle(GalleryButtonStyle(.list))
    #endif
  }
  @ViewBuilder func galleryRowStyle() -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: .row)).focusEffectDisabled()
    #else
      self.buttonStyle(GalleryButtonStyle(.row))
    #endif
  }
  @ViewBuilder func tabStyle() -> some View {
    #if os(tvOS)
      self.buttonStyle(RemoteStyle(kind: .tab)).focusEffectDisabled()
    #else
      self.buttonStyle(GalleryButtonStyle(.text))
    #endif
  }
}
#if !os(tvOS)
  /// The button owns its padding. Hover only changes the paint inside the
  /// target, so adjoining items never overlap or move as the pointer passes.
  struct GalleryButtonStyle: ButtonStyle {
    enum Kind { case text, toolbar, row, list, primary, play, link, lyric }
    let kind: Kind

    init(_ kind: Kind) { self.kind = kind }

    func makeBody(configuration: Configuration) -> some View {
      Surface(kind: kind, pressed: configuration.isPressed, label: configuration.label)
    }
    private struct Surface: View {
      let kind: Kind
      let pressed: Bool
      let label: ButtonStyleConfiguration.Label
      @State private var hovering = false
      @Environment(\.isEnabled) private var enabled
      @Environment(\.colorSchemeContrast) private var contrast
      @Environment(\.accessibilityReduceMotion) private var reduce
      @AppStorage("still") private var still = false

      @ViewBuilder private var face: some View {
        if kind == .primary {
          label.font(.headline).padding(.horizontal, 22).frame(minHeight: 46)
            .foregroundStyle(paper)
        } else {
          #if os(iOS)
            label.padding(.horizontal, kind == .text ? 6 : 0)
              .frame(minWidth: kind == .toolbar ? 44 : nil, minHeight: 44)
          #else
            label.padding(.horizontal, kind == .text || kind == .list ? 8 : 0)
              .frame(minHeight: kind == .text ? 36 : nil)
          #endif
        }
      }

      var body: some View {
        let active = enabled && (hovering || pressed)
        let fade: Animation? = reduce || still ? nil : .easeOut(duration: active ? 0.10 : 0.07)
        let highlight = contrast == .increased || pressed ? 0.23 : 0.13
        face
          .colorMultiply(kind == .link && active ? brass : .white)
          .background {
            if kind == .primary || kind == .play {
              Capsule().fill(ink)
                .overlay(Capsule().fill(.black.opacity(active ? 0.12 : 0)))
                .animation(fade, value: active)
            } else if kind != .link {
              let fill = Color.white.opacity(active ? highlight : 0)
              Group {
                if kind == .toolbar {
                  Capsule().fill(fill).padding(3)
                } else {
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(fill)
                    .padding(.vertical, kind == .row ? 1 : kind == .text ? 6 : 3)
                }
              }.animation(fade, value: active)
            }
          }
          .contentShape(Rectangle())
          .onHover { hovering = $0 && enabled }
          .onChange(of: enabled) { if !enabled { hovering = false } }
          .onDisappear { hovering = false }
          .opacity(enabled ? pressed ? 0.72 : 1 : kind == .lyric ? 1 : 0.44)
      }
    }
  }
#endif
