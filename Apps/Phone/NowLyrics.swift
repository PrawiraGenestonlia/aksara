import AksaraKit
import SwiftUI

private enum Display: String, CaseIterable {
  case cover = "Artwork"
  case lyrics = "Lyrics"
  case stage = "Stage"
  var icon: String {
    switch self {
    case .cover: "square.stack"
    case .lyrics: "quote.bubble"
    case .stage: "sparkles"
    }
  }
}

struct NowLyrics: View {
  let spotify: SpotifySession
  let studies: PhoneStudies
  let settings: () -> Void
  let close: () -> Void
  @State private var matched: Recording?
  @State private var result: LyricsLibrary.Result?
  @State private var error: String?
  @State private var attempt = 0
  @State private var immersive = false
  @State private var scrub: Double?
  @AppStorage("playerDisplay") private var display = Display.stage
  @AppStorage("syncOffset") private var delay = 0.0
  @AppStorage("still") private var still = false
  @AppStorage("larger") private var larger = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Namespace private var tab
  private var track: PlayingTrack? { studies.active ? nil : spotify.track }
  private var title: String { track?.song.title ?? studies.song?.name ?? "Aksara" }
  private var artist: String { track?.artists ?? "Aksara Studio" }
  private var playing: Bool { track?.playing ?? studies.playing }
  private var score: Score? {
    studies.active ? studies.song?.score : (matched == song ? result?.score : nil)
  }
  private var duration: Micros { track?.song.duration ?? studies.song?.score.duration ?? 1 }
  private var seed: Int {
    track.map { $0.song.title.utf8.reduce(0) { ($0 + Int($1)) % 3 } } ?? studies.index
  }
  private var colors: Palette { Palette(seed) }
  private var motion: Bool { !reduce && !still }
  private var disabled: Bool { track != nil && (spotify.sending || spotify.busy) }
  private var source: String { track == nil ? "Studio sessions" : "Spotify" }
  private var song: Recording? { spotify.lyricsEnabled ? track?.song : nil }
  private var position: Micros? {
    if let scrub { return Micros(scrub) }
    if let track { return track.position(at: uptime()) }
    return studies.frame().1
  }

  var body: some View {
    GeometryReader { proxy in
      let landscape = proxy.size.width > proxy.size.height
      let compact = proxy.size.height < 720
      if immersive && display == .stage && score != nil {
        content.ignoresSafeArea()
          .accessibilityAction(named: "Show controls") { immersive = false }
      } else {
        VStack(spacing: compact ? 5 : 14) {
          HStack {
            Button(action: close) {
              Image(systemName: track == nil ? "xmark" : "chevron.down").glassIcon()
            }
            .accessibilityLabel(track == nil ? "Stop session" : "Minimize player")
            Spacer()
            VStack(spacing: 4) {
              Text(source.uppercased()).font(.system(size: 11, weight: .bold)).tracking(2)
              Text(verbatim: track?.device ?? "On this iPhone").font(.caption).opacity(0.73)
                .lineLimit(1)
            }
            Spacer()
            Button(action: settings) { Image(systemName: "slider.horizontal.3").glassIcon() }
              .accessibilityLabel("Settings")
          }.padding(.horizontal, 22).padding(.top, 4)
          if landscape {
            HStack(spacing: 18) {
              content
              VStack(spacing: 6) {
                metadata
                transport(small: true)
                modes
              }.frame(width: min(365, proxy.size.width * 0.47))
            }
          } else {
            if display != .cover { metadata }
            content
            if display == .cover { metadata }
            transport(small: compact)
            modes.padding(.top, compact ? 0 : 8)
          }
        }.padding(.bottom, compact ? 4 : 10)
      }
    }
    .statusBarHidden(immersive && score != nil)
    .persistentSystemOverlays(immersive && score != nil ? .hidden : .automatic)
    .animation(motion ? .easeInOut(duration: 0.26) : nil, value: immersive)
    .background(
      RoomLight(colors: colors, moving: playing).animation(
        motion ? .easeInOut(duration: 0.28) : nil, value: seed)
    )
    .buttonStyle(TouchDown())
    .onChange(of: playing && immersive && score != nil, initial: true) { _, on in
      UIApplication.shared.isIdleTimerDisabled = on
    }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    #if DEBUG && targetEnvironment(simulator)
      .onAppear { if CommandLine.arguments.contains("--immersive") { immersive = true } }
    #endif
    .onChange(of: track?.song) { scrub = nil }
    .onChange(of: spotify.lyricsEnabled) { immersive = false }
    .onChange(of: studies.index) { scrub = nil }
    .sensoryFeedback(.selection, trigger: display)
    .task(id: Lookup(song: song, attempt: attempt)) {
      matched = nil
      result = nil
      error = nil
      guard let song else { return }
      do {
        if attempt > 0 { await LyricsLibrary.shared.clear() }
        let id = Bundle.main.object(forInfoDictionaryKey: "AksaraLyricsAppID") as? String ?? ""
        let found = try await LyricsLibrary.shared.lookup(song, appID: id)
        try Task.checkCancellation()
        matched = song
        result = found
      } catch {
        if !Task.isCancelled { self.error = error.localizedDescription }
      }
    }
  }

  private struct Lookup: Equatable {
    let song: Recording?
    let attempt: Int
  }

  private var metadata: some View {
    HStack(spacing: 14) {
      if display != .cover {
        Button {
          change(.cover)
        } label: {
          cover.frame(width: 58, height: 58)
        }.accessibilityLabel("Show artwork")
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: title).font(.system(size: display == .cover ? 27 : 21, weight: .bold))
          .tracking(-0.55).minimumScaleFactor(0.77)
        Text(verbatim: artist).font(.subheadline.weight(.medium)).opacity(0.72)
      }.lineLimit(1)
      Spacer(minLength: 0)
      if track != nil, !spotify.canControl {
        Button(action: settings) {
          Label("Enable controls", systemImage: "lock.open").font(.caption.weight(.semibold))
            .padding(.horizontal, 12).frame(minHeight: 44).crystal(Capsule())
        }.disabled(spotify.busy)
      } else if let track, !track.song.id.isEmpty,
        let url = URL(string: "https://open.spotify.com/track/" + track.song.id)
      {
        Link(destination: url) { Image(systemName: "arrow.up.right").glassIcon() }
          .accessibilityLabel("Open track in Spotify")
      }
    }.padding(.horizontal, 26)
  }

  private var cover: some View {
    AsyncImage(
      url: track?.cover, transaction: Transaction(animation: motion ? .easeOut(duration: 0.2) : nil)
    ) { phase in
      if let image = phase.image {
        image.resizable().scaledToFit()
      } else {
        HorizonPrint(index: seed)
          .clipShape(RoundedRectangle(cornerRadius: display == .cover ? 26 : 12))
      }
    }.aspectRatio(1, contentMode: .fit)
      .shadow(
        color: .black.opacity(0.33), radius: display == .cover ? 25 : 6,
        y: display == .cover ? 15 : 3)
  }

  @ViewBuilder private var content: some View {
    ZStack {
      if display == .cover {
        cover.padding(.horizontal, 32).padding(.vertical, 8)
          .scaleEffect(playing || !motion ? 1 : 0.91)
          .animation(motion ? .spring(duration: 0.42, bounce: 0.1) : nil, value: playing)
      } else if let score {
        TimelineView(
          .animation(minimumInterval: display == .stage && playing && motion ? 1 / 60.0 : 1 / 15.0)
        ) { _ in
          if let position {
            let time = position - Micros(delay * 1000)
            if display == .stage {
              Stage(score: score, time: time, still: still, larger: larger, transparent: !immersive)
                .mask(
                  LinearGradient(
                    stops: [
                      .init(color: immersive ? .black : .clear, location: 0),
                      .init(color: .black, location: 0.13), .init(color: .black, location: 0.87),
                      .init(color: immersive ? .black : .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom))
            } else {
              LyricScroll(
                score: score, time: time, large: larger, motion: motion, accent: colors.sun
              ) { send(.seek($0 + Micros(delay * 1000))) }
              .id(track?.song.id.isEmpty == false ? track?.song.id ?? title : title)
            }
          } else {
            ProgressView("Refreshing playback…")
          }
        }
        .contentShape(Rectangle()).onTapGesture { if display == .stage { immersive.toggle() } }
        .overlay(alignment: .bottomTrailing) {
          if display == .stage && !immersive {
            Button {
              immersive = true
            } label: {
              Image(systemName: "arrow.up.left.and.arrow.down.right").glassIcon()
            }
            .accessibilityLabel("Full screen").padding(.trailing, 24)
          }
        }
      } else if !spotify.lyricsEnabled {
        VStack(spacing: 16) {
          Image(systemName: "quote.bubble").font(.largeTitle)
          Text("Follow the lyrics").font(.title.bold())
          Text("Share the song title, artist, album and duration with LRCLIB while Aksara is open.")
            .font(.subheadline).opacity(0.8)
          Button {
            spotify.enableLyrics(true)
          } label: {
            Text("Show synced lyrics").font(.headline).padding(.horizontal, 26).frame(height: 52)
              .background(ink, in: Capsule()).foregroundStyle(paper)
          }
        }.padding(32).multilineTextAlignment(.center)
      } else if let result, matched == song {
        ScrollView {
          Text(verbatim: result.text).font(.system(size: larger ? 34 : 28, weight: .bold))
            .lineSpacing(7).frame(maxWidth: .infinity, alignment: .leading).padding(28)
        }
      } else if let error {
        VStack(spacing: 18) {
          Image(systemName: "music.note").font(.largeTitle)
          Text(error).multilineTextAlignment(.center)
          Button {
            attempt += 1
          } label: {
            Label("Try again", systemImage: "arrow.clockwise").padding(.horizontal, 18).frame(
              height: 44
            ).crystal(Capsule())
          }
        }.padding(36)
      } else {
        ProgressView("Finding lyrics…")
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .transition(motion ? .opacity.combined(with: .scale(scale: 0.96)) : .opacity)
  }

  private func send(_ action: PlaybackCommand) {
    if let track {
      if !spotify.canControl {
        settings()
        return
      }
      spotify.send(action, song: track.song)
    } else {
      switch action {
      case .play, .pause: studies.toggle()
      case .seek(let micros): studies.seek(Double(micros) / 1e6)
      case .previous: studies.select((studies.index + 2) % 3)
      case .next: studies.select((studies.index + 1) % 3)
      default: break
      }
    }
  }

  private func key(
    _ icon: String, _ label: String, _ action: PlaybackCommand, on: Bool = false,
    large: Bool = false
  ) -> some View {
    Button {
      send(action)
    } label: {
      Image(systemName: icon).font(.system(size: large ? 26 : 19, weight: .medium))
        .foregroundStyle(on ? colors.sun : ink.opacity(large ? 1 : 0.74)).frame(
          width: 44, height: 48
        )
        .overlay(alignment: .bottom) {
          if on { Circle().fill(colors.sun).frame(width: 4, height: 4) }
        }
    }.accessibilityLabel(label).disabled(track?.allows(action) == false).opacity(
      track?.allows(action) == false ? 0.34 : 1)
  }

  private func transport(small: Bool) -> some View {
    VStack(spacing: small ? 0 : 6) {
      TimelineView(.animation(minimumInterval: 1 / 10.0)) { _ in
        let t = position ?? 0
        VStack(spacing: -3) {
          Slider(value: Binding(get: { Double(t) }, set: { scrub = $0 }), in: 0...Double(duration))
          { editing in
            if !editing, let target = scrub {
              send(.seek(Micros(target)))
              scrub = nil
            }
          }.tint(ink).accessibilityLabel("Playback position").accessibilityValue(clock(t))
            .disabled(track?.allows(.seek(0)) == false || disabled)
          HStack {
            Text(clock(t))
            Spacer()
            if track != nil && result != nil && display != .cover {
              Text(result?.score == nil ? "LRCLIB  ·  PLAIN TEXT" : "LRCLIB  ·  SYNCED").font(
                .system(size: 9, weight: .bold)
              ).tracking(1.3)
            }
            Spacer()
            Text("−" + clock(duration - t))
          }.font(.caption.monospacedDigit().weight(.medium)).opacity(0.75)
        }
      }
      HStack(spacing: 0) {
        if let track {
          key(
            "shuffle", track.shuffle ? "Turn shuffle off" : "Turn shuffle on",
            .shuffle(!track.shuffle), on: track.shuffle)
        } else {
          Spacer().frame(width: 34)
        }
        Spacer()
        key("backward.fill", "Previous", .previous, large: true)
        Spacer()
        Button {
          send(playing ? .pause : .play)
        } label: {
          ZStack {
            Circle().fill(ink).shadow(color: colors.glow.opacity(0.32), radius: 16, y: 4)
            if spotify.sending {
              ProgressView().tint(paper)
            } else {
              Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: small ? 24 : 29, weight: .bold)).foregroundStyle(paper)
                .contentTransition(motion ? .symbolEffect(.replace) : .identity)
            }
          }.frame(width: small ? 58 : 72, height: small ? 58 : 72)
        }.accessibilityLabel(playing ? "Pause" : "Play")
          .disabled(track?.allows(playing ? .pause : .play) == false)
          .opacity(track?.allows(playing ? .pause : .play) == false ? 0.45 : 1)
        Spacer()
        key("forward.fill", "Next", .next, large: true)
        Spacer()
        if let track {
          key(
            track.repeatMode == .track ? "repeat.1" : "repeat",
            "Repeat, " + track.repeatMode.rawValue,
            .repeatMode(track.repeatMode.next), on: track.repeatMode != .off)
        } else {
          Spacer().frame(width: 34)
        }
      }.disabled(disabled)
    }.padding(.horizontal, 26)
  }

  private func clock(_ value: Micros) -> String {
    let seconds = max(0, value / 1_000_000)
    return String(format: "%lld:%02lld", seconds / 60, seconds % 60)
  }

  private func change(_ value: Display) {
    withAnimation(motion ? .spring(duration: 0.36, bounce: 0.12) : nil) { display = value }
  }
  private var modes: some View {
    HStack(spacing: 0) {
      ForEach(Display.allCases, id: \.self) { item in
        Button {
          change(item)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: item.icon)
            Text(item.rawValue)
          }.font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(item == display ? paper : ink)
            .background {
              if item == display { Capsule().fill(ink).matchedGeometryEffect(id: "tab", in: tab) }
            }
        }.accessibilityAddTraits(item == display ? .isSelected : [])
      }
    }.padding(4).crystal(Capsule()).padding(.horizontal, 24)
  }
}
