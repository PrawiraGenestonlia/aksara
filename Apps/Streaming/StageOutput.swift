#if !os(tvOS)
  import AksaraKit
  import AksaraServices
  import SwiftUI

  // Share the chosen performance, never a screenshot or an independent
  // playback clock. One lookup and one listening session serve all surfaces.
  struct StageFeed: Equatable {
    let song: Recording
    let score: Score?
    let style: StageDesign
    let mode: RoomMode
    let shift, arrived: Micros
    let revealed: Micros?
    let still, larger, reading: Bool
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      var rehearsal: Micros?
      var rehearsalDuration: Micros = 20_000_000
    #endif

    static func == (a: Self, b: Self) -> Bool {
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if a.rehearsal != b.rehearsal || a.rehearsalDuration != b.rehearsalDuration { return false }
      #endif
      return a.song == b.song && a.score?.cues == b.score?.cues && a.style.pair == b.style.pair
        && a.style.hues == b.style.hues && a.style.analysis?.source == b.style.analysis?.source
        && a.style.pace == b.style.pace && a.style.contrast == b.style.contrast
        && a.arrived == b.arrived && a.revealed == b.revealed
        && a.mode == b.mode && a.shift == b.shift && a.still == b.still
        && a.larger == b.larger && a.reading == b.reading
    }

    @MainActor func time(_ session: ListeningSession) -> Micros? {
      guard session.lyricsEnabled, let track = session.track, track.song == song else { return nil }
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if let rehearsal { return (uptime() - rehearsal) % rehearsalDuration - shift }
      #endif
      return track.position(at: uptime()).map { $0 - shift }
    }
  }

  @MainActor @Observable final class StageOutput {
    static let shared = StageOutput()
    var feed: StageFeed?
    var external = false
    let pip = PhonePicture()
    var floating: Bool { pip.running }
    #if os(macOS)
      let cast = MacAirPlay()
    #endif
    var presenting: Bool { external || floating }

    func clear() {
      feed = nil
      pip.stop()
      #if os(macOS)
        cast.stop()
      #endif
    }
  }

  struct ProjectedStage: View {
    let playback: ListeningSession
    var small = false
    private let output = StageOutput.shared

    var body: some View {
      TimelineView(.animation(minimumInterval: playback.track?.playing == true ? 1 / 30.0 : 0.25)) {
        _ in
        ZStack {
          paper
          if let feed = output.feed, let now = feed.time(playback) {
            let singing = feed.reading && feed.score != nil
            Stage(
              score: singing ? nil : feed.score ?? .instrumental, time: now,
              still: feed.still, larger: feed.larger || small, design: feed.style,
              settled: playback.track?.playing != true, overrideMode: feed.mode)
            if singing, let score = feed.score {
              paper.opacity(0.6)
              SingAlong(
                score: score, time: now, still: feed.still,
                large: feed.larger || small, active: score.indices(at: now))
            } else if feed.mode == .world && !feed.still, let track = playback.track {
              let host = uptime()
              let opening = Score.opening(at: host - feed.arrived)
              let entry = feed.score?.leadIn(at: now) ?? opening
              let manual = feed.revealed.map { max(0, 1 - Double(host - $0) / 285_000) } ?? 1
              let visibility = min(entry, opening, manual)
              if visibility > 0 {
                let change = playback.sequence.change
                WorldPressing(
                  track: track, colors: StageColors(style: feed.style), position: now,
                  visibility: visibility, exchange: RecordMotion(change, at: host),
                  waiting: false, controls: false)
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
    let playback: ListeningSession
    private let output = StageOutput.shared
    @Binding var options: Bool
    @Binding var hidden: Bool
    @State private var sharing = false

    private func togglePicture() {
      if output.floating { output.pip.stop() } else { output.pip.start(playback) }
      options = false
    }

    var body: some View {
      let title = output.floating ? "Close Picture in Picture" : "Picture in Picture"
      let icon = output.floating ? "pip.exit" : "pip.enter"
      #if os(macOS)
        GalleryMenuItem(label: title, icon: icon, action: togglePicture)
          .disabled(!PhonePicture.supported)
        AirPlayControl(playback: playback, cast: output.cast)
      #else
        VStack(spacing: 2) {
          GalleryMenuItem(label: title, icon: icon, action: togglePicture)
            .disabled(!PhonePicture.supported)
          GalleryMenuItem(label: output.external ? "On display" : "AirPlay", icon: "airplayvideo") {
            sharing = true
          }
          .confirmationDialog("AirPlay", isPresented: $sharing, titleVisibility: .visible) {
            Button("Show fullscreen") {
              options = false
              hidden = true
            }
            Button("Cancel", role: .cancel) {}
          } message: {
            Text(
              "Choose Screen Mirroring in Control Center, then select your TV. Keep this app open. For a mirrored screen, turn your phone sideways and use fullscreen."
            )
          }
        }
      #endif
    }
  }
#endif

#if !os(tvOS)
  struct OutputLifecycle: ViewModifier {
    let playback: ListeningSession
    @Environment(\.scenePhase) private var phase
    private let output = StageOutput.shared

    func body(content: Content) -> some View {
      content
        .background {
          PictureSource(controller: output.pip)
            .aspectRatio(16 / 9, contentMode: .fit)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        #if os(iOS)
          .modifier(ExternalStage(playback: playback))
            #if DEBUG && targetEnvironment(simulator)
              .overlay(alignment: .top) {
                if playback.proof && previewArguments.contains("--video-print") {
                  PictureProof(playback: playback)
                  .aspectRatio(16 / 9, contentMode: .fit)
                  .accessibilityIdentifier("picture-proof")
                }
              }
            #endif
          .onChange(of: output.floating) {
            if !output.floating && phase == .background { playback.setActive(false) }
          }
        #else
          .background {
            CastSurface(player: output.cast.player).allowsHitTesting(false).accessibilityHidden(
              true)
          }
        #endif
        .onChange(of: playback.connected && playback.lyricsEnabled) {
          if !playback.connected || !playback.lyricsEnabled { output.clear() }
        }
        .onChange(of: playback.sequence.snapshot?.song) {
          if playback.sequence.snapshot == nil { output.feed = nil }
        }
    }
  }
#endif

#if os(iOS)
  private struct ExternalStage: ViewModifier {
    let playback: ListeningSession

    @ViewBuilder func body(content: Content) -> some View {
      #if compiler(>=6.4)
        if #available(iOS 27, *) {
          content.sceneAccessory {
            ExternalNonInteractiveAccessory {
              ProjectedStage(playback: playback)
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
