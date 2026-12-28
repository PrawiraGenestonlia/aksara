#if os(macOS)
  import SwiftUI
  import AksaraKit
  import AksaraServices

  struct CompactPlayer: View {
    let session: ListeningSession
    let menu: Bool
    @Environment(\.openWindow) var openWindow
    var body: some View {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          if !menu { Spacer().frame(width: 66) }
          Text(session.track?.compactOutput ?? "Now Playing").font(.callout).lineLimit(1)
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
        if let t = session.track {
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
          Text(session.changing ? "Changing records…" : session.message).font(.headline).lineLimit(
            2)
        }
        if let feedback = session.feedback {
          Text(feedback).font(.caption).foregroundStyle(.secondary)
        }
      }.buttonStyle(.plain).padding(16).frame(width: 336, alignment: .leading)
        .foregroundStyle(ink).background(LibraryBackdrop()).preferredColorScheme(.dark)
        .onAppear { session.visible(menu ? "menu" : "mini", true) }
        .onDisappear { session.visible(menu ? "menu" : "mini", false) }
    }
    func control(_ t: PlayingTrack, _ command: PlaybackCommand, _ icon: String, _ label: String)
      -> some View
    {
      Button {
        session.send(command, song: t.song)
      } label: {
        Image(systemName: icon).frame(width: 26, height: 25)
      }.help(label).accessibilityLabel(label).disabled(
        session.sending || !session.canControl || !t.allows(command))
    }
  }
#endif

#if os(macOS)
  /// A plain SwiftUI button need not take keyboard focus when clicked on macOS.
  /// Keep shortcuts local to the main player, including when its controls are hidden.
  struct PlayerWindowKeys: NSViewRepresentable {
    let escape: () -> Void
    let togglePlayback: (() -> Void)?
    final class Target: NSView {
      var back: (() -> Void)?
      var togglePlayback: (() -> Void)?
      private var registration: Any?
      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        registration = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
          guard event.keyCode == 53 || event.keyCode == 49,
            event.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty,
            let self, let host = self.window, event.window === host, host.attachedSheet == nil,
            (host.firstResponder as? NSTextView)?.hasMarkedText() != true
          else { return event }
          if event.keyCode == 49 {
            guard let togglePlayback = self.togglePlayback, !(host.firstResponder is NSTextView),
              !(host.firstResponder is NSControl)
            else { return event }
            if !event.isARepeat { togglePlayback() }
          } else if !event.isARepeat {
            self.back?()
          }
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
      target.togglePlayback = togglePlayback
      return target
    }
    func updateNSView(_ view: Target, context: Context) {
      view.back = escape
      view.togglePlayback = togglePlayback
    }
    static func dismantleNSView(_ target: Target, coordinator: ()) {
      target.stop()
      target.back = nil
      target.togglePlayback = nil
    }
  }
#endif
