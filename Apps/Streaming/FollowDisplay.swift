import AksaraKit
import AksaraServices
import SwiftUI

#if os(macOS)
  /// Let people look at the artwork without switching into manual Focus. Keep
  /// a single deadline while the pointer moves, independent of the playback clock.
  @MainActor @Observable final class GalleryControls {
    private(set) var resting = false
    // The key window may be the mini player, a popover, or nil. Target the
    // window containing this gallery, even on the first click after switching apps.
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var deadline = ContinuousClock.now
    @ObservationIgnored private var usingKeyboard = false

    // Only restore the window when Focus itself put it in full screen.
    // This state belongs to the window and survives a change of track.
    @ObservationIgnored private var enteredForFocus = false

    func enterFocus() {
      guard let window, !window.styleMask.contains(.fullScreen), !enteredForFocus else { return }
      if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
      enteredForFocus = true
      window.toggleFullScreen(nil)
    }

    func restoreWindow() {
      guard enteredForFocus, let window, window.styleMask.contains(.fullScreen) else { return }
      enteredForFocus = false
      window.toggleFullScreen(nil)
    }

    func leftFullScreen() {
      enteredForFocus = false
      reveal()
    }

    func autoHide(_ on: Bool) {
      enabled = on
      if !on {
        timeout?.cancel()
        timeout = nil
        resting = false
      } else if !resting {
        reveal()
      }
    }
    func keyboard() {
      guard enabled else { return }
      usingKeyboard = true
      reveal()
    }
    func pointerMoved() {
      usingKeyboard = false
      reveal()
    }
    func reveal() {
      if resting { resting = false }
      guard enabled else { return }
      deadline = .now + .seconds(4.5)
      guard timeout == nil, !usingKeyboard else { return }
      timeout = Task { [weak self] in
        while let next = self?.deadline {
          do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
          guard let self, !Task.isCancelled else { return }
          if self.deadline > .now { continue }
          self.timeout = nil
          if self.enabled && !self.usingKeyboard { self.resting = true }
          return
        }
      }
    }
  }

#endif

/// Keep the same corner target while Spotify is idle and while a song is playing.
struct GalleryMore: View {
  let hint: String
  let open: () -> Void
  var body: some View {
    Button(action: open) {
      Image(systemName: "ellipsis").font(.system(size: television ? 34 : 17, weight: .medium))
        .frame(width: television ? 76 : 40, height: television ? 76 : 40).contentShape(Rectangle())
    }
    .transportStyle().accessibilityLabel("More").accessibilityHint(hint).help(hint)
  }
}

/// The row height is independent of the icon or current selection. Longer
/// labels remain readable when the popover is close to the window edge.
struct GalleryMenuItem: View {
  let label: String
  let icon: String
  var detail: String?
  var submenu = false
  var selected = false
  var previewed = false
  let action: () -> Void

  private var submenuArrow: String {
    #if os(iOS)
      "chevron.right"
    #else
      "chevron.left"
    #endif
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: icon).font(.system(size: television ? 28 : 17)).frame(
          width: television ? 42 : 23)
        Text(verbatim: label).font(.system(size: television ? 29 : 15, weight: .medium))
        Spacer(minLength: 6)
        if let detail {
          Text(verbatim: detail).opacity(0.78)
            .font(.system(size: television ? 25 : 13)).lineLimit(1)
        }
        if selected {
          Image(systemName: "checkmark")
            .font(.system(size: television ? 25 : 15, weight: .semibold))
        } else if submenu {
          Image(systemName: submenuArrow).font(
            .system(size: television ? 23 : 13, weight: .semibold))
        }
      }
      .padding(.horizontal, television ? 20 : 10).frame(minHeight: television ? 68 : 39)
    }
    .galleryRowStyle()
    .background(ink.opacity(previewed ? 0.075 : 0), in: RoundedRectangle(cornerRadius: television ? 16 : 8))
    .accessibilityLabel(label).accessibilityValue(detail ?? "")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// Both paths follow the same playback clock. Only an account with playback
/// controls gets a slider. Desktop Automation is always read-only.
struct FollowPosition: View {
  let track: PlayingTrack
  let motion: Bool
  let recordVisible: Bool
  struct Seek {
    let value: Binding<Double?>
    let enabled: Bool
    let commit: (Micros) -> Void
  }
  var seeking: Seek?
  let position: () -> Micros?
  @State private var overSlider = false
  @FocusState private var adjusting: Bool

  private func clock(_ time: Micros) -> String {
    let seconds = max(0, time / 1_000_000)
    return String(format: "%lld:%02lld", seconds / 60, seconds % 60)
  }

  private func progress(_ current: Micros?, height: CGFloat) -> some View {
    Capsule().fill(ink.opacity(0.25)).frame(height: height)
      .overlay(alignment: .leading) {
        GeometryReader { bounds in
          let fraction = CGFloat(current ?? 0) / CGFloat(max(1, track.song.duration))
          Capsule().fill(ink.opacity(0.9)).frame(width: bounds.size.width * fraction)
        }
      }
  }

  @ViewBuilder private func timeline(_ current: Micros?, label: String) -> some View {
    #if os(tvOS)
      progress(current, height: 5).frame(height: 24)
    #elseif os(iOS)
      if let seeking, seeking.enabled {
        Slider(
          value: Binding(get: { Double(current ?? 0) }, set: { seeking.value.wrappedValue = $0 }),
          in: 0...Double(max(1, track.song.duration))
        ) { editing in
          if !editing, let time = seeking.value.wrappedValue {
            seeking.commit(Micros(time))
            seeking.value.wrappedValue = nil
          }
        }
        .controlSize(.small).tint(ink)
        .accessibilityLabel("Playback position").accessibilityValue(label)
      } else {
        progress(current, height: 3).frame(height: 30)
      }
    #else
      if let seeking, seeking.enabled {
        let active = overSlider || adjusting || seeking.value.wrappedValue != nil
        ZStack {
          progress(current, height: 3)
            .opacity(active ? 0 : 1).allowsHitTesting(false)
          Slider(
            value: Binding(get: { Double(current ?? 0) }, set: { seeking.value.wrappedValue = $0 }),
            in: 0...Double(max(1, track.song.duration))
          ) { editing in
            if !editing, let time = seeking.value.wrappedValue {
              seeking.commit(Micros(time))
              seeking.value.wrappedValue = nil
            }
          }
          .controlSize(.mini).focused($adjusting)
          .accessibilityLabel("Playback position").accessibilityValue(label)
          .opacity(active ? 1 : 0.01)
        }
        .frame(height: 14).contentShape(Rectangle()).onHover { overSlider = $0 }
        .animation(motion ? .easeOut(duration: 0.14) : nil, value: active)
      } else {
        progress(current, height: 2).frame(height: 14)
      }
    #endif
  }

  @ViewBuilder private func title(_ status: String, showTrack: Bool) -> some View {
    if showTrack {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 5) {
          Text(verbatim: track.song.title).fontWeight(.semibold)
          Text("·").foregroundStyle(ink.opacity(0.55))
          Text(verbatim: track.artists).foregroundStyle(ink.opacity(0.82))
        }.fixedSize()
        Text(verbatim: track.song.title).fontWeight(.semibold)
      }
    } else {
      Text(status).fontWeight(.semibold)
    }
  }

  private var showTrack: Bool { !recordVisible }

  var body: some View {
    TimelineView(.animation(minimumInterval: 0.25, paused: !track.playing)) { _ in
      let current = position().map { min(track.song.duration, max(0, $0)) }
      let active = current != nil && track.playing
      let state =
        current == nil ? "Waiting for Spotify" : active ? "Playing in Spotify" : "Paused in Spotify"
      let status = current == nil ? "Waiting" : active ? "Spotify" : "Paused"
      let details = track.song.title + " · " + track.artists + " · " + state
      let elapsed = current.map(clock) ?? "–:––"
      let length = clock(track.song.duration)
      let glyph = Image(
        systemName: current == nil ? "ellipsis" : active ? "waveform" : "pause.fill"
      )
      .font(.system(size: television ? 27 : 13, weight: .medium)).frame(width: television ? 34 : 16)
      .symbolEffect(.variableColor.iterative, options: .repeating, isActive: active && motion)
      VStack(spacing: television ? 8 : 5) {
        HStack(spacing: 6) {
          glyph.foregroundStyle(ivory).accessibilityHidden(true)
          title(status, showTrack: showTrack)
            .transition(.opacity)
        }
        .font(.system(size: television ? 27 : 13, weight: .medium))
        .animation(motion ? .easeInOut(duration: 0.32) : nil, value: showTrack)
        HStack(spacing: 10) {
          Text(verbatim: elapsed)
          timeline(current, label: elapsed + " of " + length)
          Text(verbatim: length)
        }.font(.system(size: television ? 23 : 12, weight: .medium)).monospacedDigit().opacity(0.86)
      }
      .lineLimit(1).truncationMode(.tail)
      .accessibilityElement(children: seeking == nil ? .ignore : .contain)
      .accessibilityIdentifier("track-clock")
      .accessibilityLabel(details)
      .accessibilityValue(current == nil ? "" : elapsed + " of " + length)
      .help(seeking == nil ? details + " · Use Spotify to control playback" : details)
    }
    .frame(height: television ? 84 : nil)
  }
}
