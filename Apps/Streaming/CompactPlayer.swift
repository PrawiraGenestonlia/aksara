#if os(macOS)
  import SwiftUI
  import AksaraKit

  struct CompactPlayer: View {
    let spotify: SpotifySession
    let menu: Bool
    @Environment(\.openWindow) var openWindow
    var body: some View {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          if !menu { Spacer().frame(width: 66) }
          Text(spotify.track?.compactOutput ?? "Now Playing").font(.callout).lineLimit(1)
            .foregroundStyle(seaGlass)
          Spacer()
          if menu {
            Button {
              openWindow(id: "mini")
            } label: {
              Image(systemName: "pip.enter")
            }.help("Mini Player")
          }
          Button {
            openWindow(id: "player")
            NSApp.activate()
          } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
          }.help("Open player")
        }
        if let t = spotify.track {
          HStack(spacing: 16) {
            AsyncImage(url: t.cover) { phase in
              if let image = phase.image {
                image.resizable().scaledToFit()
              } else {
                RecordSleeve(title: t.song.title)
              }
            }.id(t.song).frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
              Text(verbatim: t.song.title).font(.headline)
              Text(verbatim: t.artists).foregroundStyle(.secondary)
              HStack(spacing: 26) {
                control(t, .previous, "backward.end.fill", "Previous")
                control(
                  t, t.playing ? .pause : .play, t.playing ? "pause.fill" : "play.fill",
                  t.playing ? "Pause" : "Play")
                control(t, .next, "forward.end.fill", "Next")
              }.font(.title3).padding(.top, 6)
            }.lineLimit(1)
          }
        } else {
          Text(spotify.changing ? "Changing records…" : spotify.message).font(.headline).lineLimit(
            2)
        }
        if let feedback = spotify.feedback {
          Text(feedback).font(.caption).foregroundStyle(.secondary)
        }
      }.buttonStyle(.plain).padding(16).frame(width: 336, alignment: .leading)
        .foregroundStyle(ink).background(LibraryBackdrop()).preferredColorScheme(.dark)
        .onAppear { spotify.visible(menu ? "menu" : "mini", true) }
        .onDisappear { spotify.visible(menu ? "menu" : "mini", false) }
    }
    func control(_ t: PlayingTrack, _ command: PlaybackCommand, _ icon: String, _ label: String)
      -> some View
    {
      Button {
        spotify.send(command, song: t.song)
      } label: {
        Image(systemName: icon).frame(width: 26, height: 25)
      }.help(label).accessibilityLabel(label).disabled(
        spotify.sending || !spotify.canControl || !t.allows(command))
    }
  }
#endif

#if os(macOS)
  /// A plain SwiftUI button need not take keyboard focus when clicked on macOS.
  /// Give only the player window an Escape action, including when no field is focused.
  struct PlayerEscape: NSViewRepresentable {
    let escape: () -> Void
    final class Target: NSView {
      var back: (() -> Void)?
      private var registration: Any?
      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        registration = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
          guard event.keyCode == 53,
            event.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty,
            let self, let host = self.window, event.window === host, host.attachedSheet == nil,
            (host.firstResponder as? NSTextView)?.hasMarkedText() != true
          else { return event }
          if !event.isARepeat { self.back?() }
          return nil
        }
      }
      func stop() {
        if let registration {
          NSEvent.removeMonitor(registration)
          self.registration = nil
        }
      }
    }
    func makeNSView(context: Context) -> Target {
      let target = Target()
      target.back = escape
      return target
    }
    func updateNSView(_ view: Target, context: Context) { view.back = escape }
    static func dismantleNSView(_ target: Target, coordinator: ()) {
      target.stop()
      target.back = nil
    }
  }
#endif
