#if !os(tvOS)
  import AksaraKit
  import SwiftUI

  // Share the chosen performance, never a screenshot or an independent
  // playback clock. One lookup and one Spotify session serve all surfaces.
  struct StageFeed: Equatable {
    let song: Recording
    let score: Score?
    let style: StageDesign
    let mode: RoomMode
    let shift, arrived: Micros
    let revealed: Micros?
    let still, larger, reading: Bool
    var rehearsal: Micros?

    static func == (a: Self, b: Self) -> Bool {
      a.song == b.song && a.score?.cues == b.score?.cues && a.style.pair == b.style.pair
        && a.style.hues == b.style.hues && a.style.analysis?.source == b.style.analysis?.source
        && a.style.pace == b.style.pace && a.style.contrast == b.style.contrast
        && a.arrived == b.arrived && a.revealed == b.revealed
        && a.mode == b.mode && a.shift == b.shift && a.still == b.still
        && a.larger == b.larger && a.reading == b.reading && a.rehearsal == b.rehearsal
    }

    @MainActor func time(_ session: SpotifySession) -> Micros? {
      guard session.lyricsEnabled, let track = session.track, track.song == song else { return nil }
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if let rehearsal { return (uptime() - rehearsal) % 20_000_000 - shift }
      #endif
      return track.position(at: uptime()).map { $0 - shift }
    }
  }

  @MainActor @Observable final class StageOutput {
    static let shared = StageOutput()
    var feed: StageFeed?
    var external = false
    #if os(iOS)
      let pip = PhonePicture()
      var floating: Bool { pip.running }
    #else
      let windows = MacStages()
      var floating: Bool { windows.mini != nil }
    #endif
    var presenting: Bool { external || floating }

    func clear() {
      feed = nil
      #if os(iOS)
        pip.stop()
      #else
        windows.close()
      #endif
    }
  }

  struct ProjectedStage: View {
    let spotify: SpotifySession
    var small = false
    private let output = StageOutput.shared

    var body: some View {
      TimelineView(.animation(minimumInterval: spotify.track?.playing == true ? 1 / 30.0 : 0.25)) {
        _ in
        ZStack {
          paper
          if let feed = output.feed, let now = feed.time(spotify) {
            let singing = feed.reading && feed.score != nil
            Stage(
              score: singing ? nil : feed.score ?? .instrumental, time: now,
              still: feed.still, larger: feed.larger || small, design: feed.style,
              settled: spotify.track?.playing != true, overrideMode: feed.mode)
            if singing, let score = feed.score {
              paper.opacity(0.6)
              SingAlong(
                score: score, time: now, still: feed.still,
                large: feed.larger || small, active: score.indices(at: now))
            } else if feed.mode == .world && !feed.still, let track = spotify.track {
              let host = uptime()
              let opening = Score.opening(at: host - feed.arrived)
              let entry = feed.score?.leadIn(at: now) ?? opening
              let manual = feed.revealed.map { max(0, 1 - Double(host - $0) / 285_000) } ?? 1
              let visibility = min(entry, opening, manual)
              if visibility > 0 {
                let change = spotify.sequence.change
                WorldPressing(
                  track: track, colors: StageColors(style: feed.style), position: now,
                  visibility: visibility, exchange: RecordMotion(change, at: host),
                  outgoing: change?.outgoing, waiting: false, controls: false)
              } else if feed.score == nil {
                StageTitle(song: feed.song)
              }
            } else if feed.score == nil {
              StageTitle(song: feed.song)
            }
          } else {
            AksaraMark().frame(width: small ? 36 : 70, height: small ? 36 : 70)
          }
        }
      }.ignoresSafeArea().preferredColorScheme(.dark)
    }
  }

  struct StageTitle: View {
    let song: Recording
    var body: some View {
      GeometryReader { proxy in
        let h = min(proxy.size.width, proxy.size.height)
        VStack(spacing: h * 0.038) {
          Text(verbatim: song.title).font(.system(size: h * 0.14, weight: .medium, design: .serif))
          Text(verbatim: song.artist).font(.system(size: h * 0.076, weight: .medium))
            .opacity(0.78)
        }.lineLimit(2).minimumScaleFactor(0.5).multilineTextAlignment(.center)
          .foregroundStyle(ivory).shadow(color: .black.opacity(0.85), radius: 8)
          .frame(width: proxy.size.width * 0.85, height: proxy.size.height)
          .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
      }
    }
  }

  struct DisplayControls: View {
    let spotify: SpotifySession
    private let output = StageOutput.shared
    @Binding var options: Bool
    @Binding var hidden: Bool
    @State private var sharing = false

    var body: some View {
      HStack(spacing: 12) {
        Button {
          #if os(iOS)
            if output.floating { output.pip.stop() } else { output.pip.start(spotify) }
          #else
            output.windows.toggleMini(spotify)
          #endif
          options = false
        } label: {
          Label(
            output.floating ? "Close Picture in Picture" : "Picture in Picture",
            systemImage: output.floating ? "pip.exit" : "pip.enter"
          )
          .frame(minHeight: 44)
        }.tabStyle()
          #if os(iOS)
            .disabled(!PhonePicture.supported)
          #endif
        Spacer(minLength: 0)
        Button {
          sharing = true
        } label: {
          Label(output.external ? "On display" : "AirPlay", systemImage: "airplayvideo")
            .frame(minHeight: 44)
        }.tabStyle()
          .confirmationDialog("AirPlay", isPresented: $sharing, titleVisibility: .visible) {
            #if os(macOS)
              if output.external {
                Button("Close lyrics window") { output.windows.stage?.close() }
              } else {
                Button("Open lyrics window") {
                  output.windows.project(spotify, on: nil)
                  options = false
                }
                ForEach(NSScreen.screens.dropFirst(), id: \.self) { screen in
                  Button("Show on " + screen.localizedName) {
                    output.windows.project(spotify, on: screen)
                    options = false
                  }
                }
              }
            #endif
            Button("Show fullscreen") {
              options = false
              hidden = true
            }
            Button("Cancel", role: .cancel) {}
          } message: {
            #if os(macOS)
              Text(
                "Open the lyrics window. In Control Center, choose Screen Mirroring, select your TV and share that window. You can also extend your display and choose it here."
              )
            #else
              Text(
                "Choose Screen Mirroring in Control Center, then select your TV. Keep this app open. For a mirrored screen, turn your phone sideways and use fullscreen."
              )
            #endif
          }
      }
    }
  }

  #if os(macOS)
    /// A real second Metal surface keeps the animation sharp when resized.
    @MainActor @Observable final class MacStages: NSObject, NSWindowDelegate {
      private(set) var mini: NSPanel?
      private(set) var stage: NSWindow?
      private weak var session: SpotifySession?
      private let display = PlaybackDisplay()

      func toggleMini(_ spotify: SpotifySession) {
        if let mini {
          mini.close()
          return
        }
        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let frame = NSRect(x: area.maxX - 424, y: area.minY + 28, width: 400, height: 225)
        let panel = NSPanel(
          contentRect: frame,
          styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
          backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentAspectRatio = NSSize(width: 16, height: 9)
        panel.contentMinSize = NSSize(width: 256, height: 144)
        mini = panel
        show(panel, spotify, small: true)
      }

      func project(_ spotify: SpotifySession, on screen: NSScreen?) {
        guard stage == nil else { return }
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
          styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
          backing: .buffered, defer: false)
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = NSSize(width: 420, height: 236)
        if let screen {
          let frame = screen.visibleFrame
          window.setFrame(
            frame.insetBy(dx: frame.width * 0.09, dy: frame.height * 0.09), display: false)
        } else {
          window.center()
        }
        stage = window
        StageOutput.shared.external = true
        show(window, spotify, small: false)
        if screen != nil { window.toggleFullScreen(nil) }
      }

      private func show(_ window: NSWindow, _ spotify: SpotifySession, small: Bool) {
        session = spotify
        spotify.visible(small ? "lyrics-pip" : "lyrics-screen", true)
        window.title = small ? "Picture in Picture" : "Lyrics"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.delegate = self
        window.contentView = NSHostingView(
          rootView: ProjectedStage(spotify: spotify, small: small)
            .allowsHitTesting(false))
        if small { window.orderFront(nil) } else { window.makeKeyAndOrderFront(nil) }
      }

      func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === mini {
          session?.visible("lyrics-pip", false)
          mini = nil
        } else if window === stage {
          session?.visible("lyrics-screen", false)
          StageOutput.shared.external = false
          stage = nil
          display.update(false)
        }
      }

      func updateDisplay(_ playing: Bool) {
        display.update(stage != nil && playing)
      }
      func close() {
        mini?.close()
        stage?.close()
      }
    }
  #endif
#endif

#if !os(tvOS)
  struct OutputLifecycle: ViewModifier {
    let spotify: SpotifySession
    @Environment(\.scenePhase) private var phase
    private let output = StageOutput.shared

    func body(content: Content) -> some View {
      content
        #if os(iOS)
          .background {
            PictureSource(controller: output.pip)
            .aspectRatio(16 / 9, contentMode: .fit)
            .allowsHitTesting(false).accessibilityHidden(true)
          }
          .modifier(ExternalStage(spotify: spotify))
            #if DEBUG && targetEnvironment(simulator)
              .overlay(alignment: .top) {
                if spotify.proof && previewArguments.contains("--video-print") {
                  PictureProof(spotify: spotify)
                  .aspectRatio(16 / 9, contentMode: .fit)
                  .accessibilityIdentifier("picture-proof")
                }
              }
            #endif
          .onChange(of: output.floating) {
            if !output.floating && phase == .background { spotify.setActive(false) }
          }
        #else
          .onChange(of: output.external && spotify.track?.playing == true, initial: true) {
            output.windows.updateDisplay(output.external && spotify.track?.playing == true)
          }
        #endif
        .onChange(of: spotify.connected && spotify.lyricsEnabled) {
          if !spotify.connected || !spotify.lyricsEnabled { output.clear() }
        }
        .onChange(of: spotify.sequence.snapshot?.song) {
          if spotify.sequence.snapshot == nil { output.feed = nil }
        }
    }
  }
#endif

#if os(iOS)
  private struct ExternalStage: ViewModifier {
    let spotify: SpotifySession

    @ViewBuilder func body(content: Content) -> some View {
      #if compiler(>=6.4)
        if #available(iOS 27, *) {
          content.sceneAccessory {
            ExternalNonInteractiveAccessory {
              ProjectedStage(spotify: spotify)
                .onAppear { StageOutput.shared.external = true }
                .onDisappear { StageOutput.shared.external = false }
            }
          }
        } else {
          content
        }
      #else
        content
      #endif
    }
  }
#endif
