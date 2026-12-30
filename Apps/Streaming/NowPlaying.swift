import AksaraKit
import AksaraServices
import SwiftUI

enum LyricNotice: String {
  case instrumental = "Instrumental"
  case missing = "No synced lyrics for this recording"
  case uncertain = "Couldn’t confirm the timing. Choose another version."
  case unavailable = "Couldn’t load lyrics"
}

/// The shelf is a temporary excursion during a song. Retain one presentation
/// in RAM only, scoped to the current recording and this player window.
@MainActor final class CurrentStage {
  struct Snapshot {
    let song: Recording
    let launch: Micros
    let result: LyricsLibrary.Result?
    let choice: LyricsLibrary.Alternative?
    let style, cover: StageDesign?
    let recordTint: String?
    let automatic: Bool
    let failure: LyricNotice?
  }
  var snapshot: Snapshot?

  // The outer player survives .id(song). Retain only the last set, never
  // the previous lyric score, so an external skip can pull back as well.
  struct SetFrame {
    let design: StageDesign
    let position: Micros
    let visibility: Double
  }
  var lastSet: SetFrame?
  var leaving: SetFrame?
  private var started: Micros?
  func transition(_ change: PlaybackSequence.Change?, fallback: StageDesign) -> SetFrame? {
    guard let change, change.outgoing != nil else {
      started = nil
      leaving = nil
      return nil
    }
    if started != change.began {
      started = change.began
      leaving =
        lastSet ?? SetFrame(design: fallback, position: change.outgoingPosition, visibility: 0)
    }
    return leaving
  }
}
struct NowPlaying: View {
  let continuity: CurrentStage
  let session: ListeningSession
  let track: PlayingTrack
  let settings, library: () -> Void
  @State private var design: StageDesign?
  @State private var recordTint: String?
  @State private var sampled: StageDesign?
  @State private var sampledSong: Recording?
  @AppStorage("automaticDirection") private var automatic = true
  @State private var result: LyricsLibrary.Result?
  @State private var matched: Recording?
  @State private var failure: LyricNotice?
  @State private var attempt = 0
  @Binding var hidden: Bool
  @Binding var options: Bool
  @Environment(\.playerWindowFullscreen) private var fullscreenWindow
  @State private var readyAt: Micros?
  private var changing: Bool { session.changing }
  private var readOnly: Bool { session.spotify.readingDesktop }
  private var canFindLyrics: Bool {
    galleryViewer && (failure == .missing || failure == .uncertain) && score == nil
      && session.lyricsEnabled
  }
  @State private var recordVisible = true
  #if os(macOS)
    @Environment(GalleryControls.self) private var galleryControls
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var overTools = false
    @State private var overTrack = false
    @State private var overTransport = false
    private var canRest: Bool {
      galleryViewer && session.lyricsEnabled && !reading && track.playing && !hidden
        && !options && !correcting && !voiceOver
        && !overTools && !overTrack && !overTransport && !devices
        && scrub == nil && !projectionOnly && failure != .unavailable
    }
  #endif
  private var galleryViewer: Bool { !session.isApple }
  private var menuPresented: Bool { galleryViewer && options }
  private var resting: Bool {
    #if os(macOS)
      galleryViewer && galleryControls.resting
    #else
      false
    #endif
  }
  #if os(tvOS)
    @FocusState private var focus: Focus?
    @State private var controlsOverStage = false
    private enum Focus: Hashable {
      case stage, expand, play, more, previous, next, view, lyrics, sing, mode
      case enterFocus, playlists, output, shuffle, loop, advanced, find
      case choice(RoomMode)
    }
  #endif
  @AppStorage("readAlong") private var reading = false
  @State private var scrub: Double?
  @State private var seek: PendingSeek?
  private struct PendingSeek {
    let target: Micros
    let sent: Micros
  }
  @AppStorage("roomMode") private var mode: RoomMode = .gallery
  @State private var correcting = false
  @State private var devices = false
  private enum MenuPage { case main, modes, lyrics }
  @State private var page: MenuPage = .main
  @State private var lyricTools = false
  @State private var arrived = uptime()
  @State private var revealAt: Micros?
  @State private var picked: LyricsLibrary.Alternative?
  private let timingStore: String
  @State private var calibration: Calibration
  init(
    session: ListeningSession, track: PlayingTrack, settings: @escaping () -> Void,
    library: @escaping () -> Void, hidden: Binding<Bool>, options: Binding<Bool>,
    continuity: CurrentStage
  ) {
    self.session = session
    self.track = track
    self.settings = settings
    self.library = library
    self._hidden = hidden
    self._options = options
    self.continuity = continuity
    timingStore = session.isApple ? "appleCalibration" : "calibration"
    let defaults = UserDefaults.standard
    var saved = Calibration(defaults.data(forKey: timingStore) ?? Data())
    // Older versions mixed both services' hashed timing offsets. Migrate
    // only the matching native track so Spotify disconnect stays isolated.
    if session.isApple, let previous = defaults.data(forKey: "calibration") {
      let key = Calibration.key(song: track.song, output: track.deviceType + "|" + track.device)
      var legacy = Calibration(previous)
      if let offset = legacy[key] {
        saved[key] = saved[key] ?? offset
        legacy[key] = nil
        defaults.set(saved.data, forKey: timingStore)
        defaults.set(legacy.data, forKey: "calibration")
      }
    }
    _calibration = State(initialValue: saved)
    guard session.lyricsEnabled, let state = continuity.snapshot, state.song == track.song else {
      return
    }
    _arrived = State(initialValue: state.launch)
    _recordTint = State(initialValue: state.recordTint)
    _picked = State(initialValue: state.choice)
    _result = State(initialValue: state.result)
    _matched = State(initialValue: state.result != nil ? track.song : nil)
    _sampled = State(initialValue: state.cover)
    _sampledSong = State(initialValue: state.cover != nil ? track.song : nil)
    _failure = State(initialValue: state.failure)
    let automatic = UserDefaults.standard.object(forKey: "automaticDirection") as? Bool ?? true
    if automatic == state.automatic { _design = State(initialValue: state.style) }
    _revealAt = State(initialValue: uptime() - 1_000_000)
  }
  private var timingKey: String {
    Calibration.key(song: track.song, output: track.deviceType + "|" + track.device)
  }
  private var delay: Int { calibration[timingKey] ?? 0 }
  private func adjust(_ offset: Int?) {
    calibration[timingKey] = offset
    UserDefaults.standard.set(calibration.data, forKey: timingStore)
  }
  private func choose(_ choice: RoomMode) {
    if choice != mode || reading { revealAt = uptime() }
    withAnimation(motion ? .easeInOut(duration: 0.2) : nil) {
      mode = choice
      reading = false
      options = false
    }
  }

  private func nextMode() {
    revealAt = uptime()
    withAnimation(motion ? .easeInOut(duration: 0.2) : nil) {
      if reading { reading = false } else { mode = mode.next }
      options = false
    }
  }

  @AppStorage("still") private var still = false
  @AppStorage("larger") private var larger = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
    // A metadata fixture uses the real player clock and lyrics lookup.
    private var staged: Bool { session.proof && !previewArguments.contains("--metadata-proof") }
    @State private var studyStart: Micros?
    @State private var previewStart =
      uptime() - Micros(min(48, max(0, UserDefaults.standard.integer(forKey: "studySecond"))))
      * 1_000_000
    @State private var opening = try? Importer.read(
      "[00:08.00]The streets are silver\n[00:12.00]where the evening fell\n[00:16.00]Lights in the shallows",
      duration: 20_000_000)
    @State private var sea = try? Importer.read(
      "[00:02.20]Under the blue\n[00:05.30]A river comes alive\n[00:09.00]Deep in the current",
      duration: 20_000_000)
    @State private var previewScore = try? Importer.read(
      "[00:00.00]The streets are silver\n[00:05.31]where the evening fell\n[00:10.00]雨過天青\n[00:14.50]A window keeps the sky",
      duration: 20_000_000)
  #endif
  private var score: Score? {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if staged {
        if previewArguments.contains("--field-study") { return ScenePreview.fieldStudy }
        if previewArguments.contains("--study-pair") { return ScenePreview.study }
        if track.song.title == "Cerulean" { return sea }
        if previewArguments.contains("--rest") { return ScenePreview.intermission }
        if previewArguments.contains("--intro") { return opening }
        return previewArguments.contains("--tour") ? ScenePreview.sample : previewScore
      }
    #endif
    guard session.lyricsEnabled, track.source == session.source else { return nil }
    return picked?.result.score ?? (matched == track.song ? result?.score : nil)
  }
  private var position: Micros? {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if staged {
        if previewArguments.contains("--field-study") {
          return studyStart.map { max(0, uptime() - $0) % 55_000_000 } ?? 0
        }
        if previewArguments.contains("--study-pair") {
          return studyStart.map { max(0, uptime() - $0) % 41_000_000 } ?? 0
        }
        return (uptime() - previewStart)
          % (previewArguments.contains("--tour") ? 49_000_000 : 20_000_000)
      }
    #endif
    if let scrub { return Micros(scrub) }
    let host = uptime()
    if let seek, host - seek.sent < 2_700_000, session.feedback == nil {
      let desired = min(track.song.duration, seek.target + (track.playing ? host - seek.sent : 0))
      if let report = track.position(at: host), abs(report - desired) > 500_000 { return desired }
    }
    return track.position(at: host)
  }
  private func performance(at t: Micros) -> StageDesign {
    var style = design ?? StageDesign(song: track.song)
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if session.proof, previewArguments.contains("--field-study") {
        style = StageDesign(pair: ScenePair.all[t < 17_600_000 ? 39 : t < 34_600_000 ? 4 : 54])
      } else if session.proof, previewArguments.contains("--study-pair"),
        let pair = ScenePair.pinned(UserDefaults.standard.integer(forKey: "studyPair"))
      {
        style = StageDesign(pair: pair)
      } else if session.proof, previewArguments.contains("--exhibit") {
        let at: [Micros] = [0, 5, 9, 13, 16, 22, 27, 30, 34, 37, 42]
        let cases = [0, 9, 13, 6, 7, 45, 20, 37, 18, 2, 1]
        let i = at.lastIndex { $0 * 1_000_000 <= t } ?? 0
        style.pair = ScenePair.all[cases[i]]
      }
    #endif
    return style
  }
  #if !os(tvOS)
    var projectionOnly = false
    private var outputFeed: StageFeed? {
      guard session.lyricsEnabled, track.source == session.source else { return nil }
      var feed = StageFeed(
        song: track.song, score: score, style: performance(at: position ?? 0), mode: mode,
        shift: Micros(delay * 1000), arrived: arrived, revealed: revealAt, still: !motion,
        larger: larger, reading: reading)
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if staged {
          feed.rehearsal = studyStart ?? previewStart
          if previewArguments.contains("--tour") { feed.rehearsalDuration = 49_000_000 }
          if previewArguments.contains("--study-pair") { feed.rehearsalDuration = 41_000_000 }
          if previewArguments.contains("--field-study") { feed.rehearsalDuration = 55_000_000 }
        }
      #endif
      return feed
    }
  #else
    private var projectionOnly: Bool { false }
  #endif
  private var song: Recording? {
    session.lyricsEnabled && track.source == session.source ? track.song : nil
  }
  private var playCommand: PlaybackCommand { track.playing ? .pause : .play }
  private var motion: Bool { !reduce && !still }

  private var following: Bool { reading && score != nil }
  private var plain: Bool { reading && result != nil && matched == song && score == nil }
  private var canHide: Bool { session.lyricsEnabled && !plain }
  private var introOnly: Bool { score == nil && session.lyricsEnabled && !plain }
  private func enterFocus() {
    options = false
    hidden = true
    #if os(macOS)
      if galleryViewer { galleryControls.enterFocus() }
    #endif
  }

  private func showStage() {
    #if os(macOS)
      if resting {
        galleryControls.reveal()
        return
      }
    #endif
    if options {
      options = false
    } else if hidden || canHide {
      // Only the explicit Focus action may change the Mac window's size.
      hidden.toggle()
    }
  }
  @ViewBuilder private var performanceLayer: some View {
    lyricStage
      .ignoresSafeArea()
      #if os(tvOS)
        .contentShape(Rectangle()).focusable(hidden || controlsOverStage).focusEffectDisabled()
        .focused($focus, equals: .stage)
        .onTapGesture {
          // Keep Select on the artwork until the user navigates to a button.
          // A second click can then put the controls away without opening More.
          guard hidden || controlsOverStage else { return }
          controlsOverStage = hidden && galleryViewer
          hidden.toggle()
        }
        .onMoveCommand { direction in
          if controlsOverStage {
            focus = direction == .up ? .more : .play
          } else if hidden && (direction == .down || direction == .up) {
            hidden = false
          }
        }
        .accessibilityHint(hidden ? "Select to show controls" : "Select to hide controls")
      #else
        .contentShape(Rectangle()).onTapGesture(perform: showStage)
      #endif
  }

  @ViewBuilder private var lyricStage: some View {
    let shift = Micros(delay * 1000)
    let waiting = changing
    let swap = session.sequence.change
    let lyrics = waiting ? nil : score
    let smallText = following && !hidden && !television
    TimelineView(
      .animation(
        minimumInterval: track.playing || swap != nil
          ? (motion ? 1 / (television ? 30.0 : 60.0) : 1 / 15.0) : 0.25
      )
    ) { _ in
      let host = uptime()
      let now = waiting ? nil : position
      let t = (now ?? 0) - shift
      let exchange = RecordMotion(swap, at: host, still: !motion)
      let loading =
        motion && readyAt != nil ? min(1, max(0, 1 - Double(host - (readyAt ?? 0)) / 240_000)) : 0
      let fade = Score.opening(at: max(0, host - arrived), still: !motion)
      let requested =
        revealAt.map { motion ? max(0, min(1, 1 - Double(host - $0) / 285_000)) : 0 } ?? 1
      let opening = lyrics?.leadIn(at: t, still: !motion) ?? (introOnly ? fade : 0)
      let quiet = min(opening, fade, requested)
      // A late lookup or a retry must never bring back a departed platter.
      let handoff = max(exchange.visibility, loading * fade)
      // A vocal pickup can start on the first beat. Yield to the incoming
      // words immediately, including when joining a song halfway through.
      let singing = lyrics.map { !$0.indices(at: t).isEmpty } ?? false
      let landed = min(requested, singing ? min(handoff, loading * 0.32) : handoff)
      let ordinary = waiting ? 1 : smallText ? 0 : max(quiet, landed)
      let portal = mode == .world && motion && session.lyricsEnabled && !reading
      let incoming = performance(at: t)
      let previous = portal ? continuity.transition(swap, fallback: incoming) : nil
      let zoom = WorldExchange(swap, at: host, from: previous?.visibility ?? 0, still: !portal)
      let leaving = zoom?.departing == true
      let style = leaving ? previous?.design ?? incoming : incoming
      // In the gallery, controls float over the full-size print. Showing or
      // hiding them must never re-typeset the current line or move the vinyl.
      let chrome = !hidden && !galleryViewer
      let stageTime = leaving ? (previous?.position ?? t) + (zoom?.elapsed ?? 0) : t
      let slide =
        zoom?.slide ?? ((1 - min(exchange.arrival, exchange.placement)) * exchange.direction)
      let show = zoom.map { leaving ? $0.visibility : max(quiet, $0.visibility) } ?? ordinary
      ZStack {
        if !waiting || portal {
          Stage(
            score: portal && (waiting || leaving)
              ? Score.instrumental
              : following || now == nil
                ? nil : lyrics ?? (session.lyricsEnabled ? Score.instrumental : nil),
            time: stageTime,
            still: still,
            larger: larger, design: style, controls: chrome,
            settled: !track.playing || scrub != nil
          )
          .visualEffect { content, geometry in
            let frame = RecordFraming(
              geometry.size, controls: chrome, visibility: show,
              slide: slide, exchange: zoom != nil)
            return content.scaleEffect(portal ? frame.scale : 1)
              .offset(portal ? frame.offset : .zero)
          }
          .opacity(portal ? 1 : 1 - show)
          .accessibilityHidden(following || show >= 1)
          if following || plain || !session.lyricsEnabled {
            paper.opacity(0.58).allowsHitTesting(false)
          }
        }
        if show > 0 && portal {
          WorldPressing(
            track: track, colors: StageColors(style: style.forWorld()), position: stageTime,
            visibility: show,
            exchange: exchange, waiting: waiting || leaving, controls: chrome, change: zoom
          )
          .accessibilityHidden(galleryViewer && !hidden && !resting && !recordVisible)
        } else if show > 0 {
          RecordWall().opacity(show * (mode == .midnight ? 0.28 : 0.84))
          Instrumental(
            track: track, position: now ?? 0, visibility: show, still: !motion,
            lowLight: mode == .midnight, controls: chrome, exchange: exchange,
            outgoing: swap?.outgoing, sleeve: swap?.sleeve ?? recordTint, waiting: waiting
          )
          .accessibilityHidden(galleryViewer && !hidden && !resting && !recordVisible)
        }
        if following && !smallText, let lyrics, show < 0.5 {
          SingAlong(
            score: lyrics, time: t, still: !motion, large: larger, active: lyrics.indices(at: t)
          )
          .accessibilityIdentifier("sing-along")
        }
      }
      .onChange(of: host, initial: true) {
        if portal && !leaving && !waiting {
          continuity.lastSet = .init(design: incoming, position: t, visibility: show)
        }
      }
      // The record already carries the title. Hand it to the footer at
      // the same point that the renderer hands accessibility to the stage.
      .onChange(of: show >= 0.5, initial: true) { _, visible in
        recordVisible = visible
      }
    }
  }

  var body: some View {
    GeometryReader { box in
      let wide = box.size.width > 620
      let compact = box.size.height < 460
      ZStack {
        if !projectionOnly { performanceLayer.accessibilityHidden(menuPresented) }
        if !hidden && !projectionOnly {
          if galleryViewer {
            LinearGradient(
              stops: [
                .init(color: .black.opacity(0.24), location: 0),
                .init(color: .clear, location: 0.17),
                .init(color: .clear, location: 0.80),
                .init(color: .black.opacity(0.72), location: 1),
              ], startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            .opacity(resting ? 0 : 1)
          }
          // A tvOS panel owns focus exclusively. Unmount the buttons behind
          // it so the remote cannot jump to a disappearing or disabled target.
          if !television || !menuPresented {
            VStack(spacing: compact ? 3 : 10) {
              header(wide: wide)
                .opacity(changing && !galleryViewer ? 0 : 1)
                .accessibilityHidden(changing && !galleryViewer).allowsHitTesting(
                  !changing || galleryViewer
                )
                #if os(tvOS)
                  .focusSection()
                #endif
              content
              Group {
                if galleryViewer {
                  galleryBar
                } else {
                  transport(wide: wide, compact: compact, roomy: box.size.width >= 370)
                }
              }
              #if os(tvOS)
                .focusSection()
              #endif
            }.padding(.horizontal, television ? 36 : wide ? 34 : box.size.width < 332 ? 8 : 18)
              .padding(.vertical, television ? 24 : compact ? 4 : galleryViewer && wide ? 19 : 10)
              .opacity(resting ? 0 : 1).disabled(menuPresented)
              .allowsHitTesting(!resting && !menuPresented)
              .accessibilityHidden(resting || menuPresented)
              .transition(motion ? .opacity.combined(with: .offset(y: 8)) : .identity)
          }
          if menuPresented { galleryPanel }
        }
      }
      .animation(motion ? .easeOut(duration: 0.22) : nil, value: hidden)
      .animation(motion && !television ? .easeOut(duration: 0.18) : nil, value: menuPresented)
      #if os(macOS)
        .animation(motion ? .easeInOut(duration: resting ? 0.62 : 0.18) : nil, value: resting)
        .onChange(of: canRest, initial: true) { _, enabled in
          galleryControls.autoHide(enabled)
        }
        .onContinuousHover { phase in
          if galleryViewer && !hidden, case .active = phase { galleryControls.pointerMoved() }
        }
      #endif
    }.background(paper.ignoresSafeArea())
      #if !os(tvOS)
        .onChange(of: outputFeed, initial: true) { _, feed in
          StageOutput.shared.feed = feed
        }
        .allowsHitTesting(!projectionOnly)
        .accessibilityHidden(projectionOnly)
      #endif
      #if os(iOS)
        .statusBarHidden(hidden).persistentSystemOverlays(hidden ? .hidden : .automatic)
      #endif
      #if os(tvOS)
        .onExitCommand {
          if menuPresented && page != .main && focus != .mode && focus != .lyrics {
            focus = page == .modes ? .mode : .lyrics
          } else if options {
            options = false
          } else if hidden {
            hidden = false
          } else {
            library()
          }
        }
        .onPlayPauseCommand { send(playCommand) }
        .onChange(of: hidden) {
          focus = hidden || controlsOverStage ? .stage : galleryViewer ? .more : .expand
        }
        .onChange(of: options) {
          if galleryViewer {
            focus = hidden ? .stage : options ? initialMenuFocus : .more
          } else {
            if options {
              focus = lyricTools ? (score != nil || result != nil ? .sing : .find) : .advanced
            } else {
              focus = lyricTools ? .lyrics : .more
            }
          }
        }
        .onChange(of: focus) { _, next in
          if let next, next != .stage { controlsOverStage = false }
          guard menuPresented else { return }
          switch next {
          case .mode: page = .modes
          case .lyrics: page = .lyrics
          case .enterFocus, .playlists, .output, .shuffle, .loop, .advanced: page = .main
          default: break
          }
        }
        .onAppear {
          if menuPresented {
            focus = initialMenuFocus
          } else if hidden {
            focus = .stage
          } else if let swap = session.sequence.change, let landed = swap.confirmed,
            landed > swap.began, swap.outgoing != nil, uptime() - landed < 300_000
          {
            focus = swap.backwards ? .previous : .next
          } else {
            focus = .play
          }
        }
        .buttonStyle(RemoteStyle(kind: .transport)).focusEffectDisabled()
      #else
        .transportStyle()
      #endif
      .onChange(of: options) { if !options { page = .main } }
      .sheet(isPresented: $devices) {
        NavigationStack { PlaybackDevices(spotify: session.spotify, standalone: true) }
          .preferredColorScheme(.dark)
          #if os(macOS)
            .frame(width: 460, height: 480)
          #elseif os(tvOS)
            .frame(idealWidth: 850, idealHeight: 790)
            .presentationSizing(.fitted)
          #endif
      }
      .theater($correcting) {
        RecordingPicker(
          track: track,
          use: { choice in
            picked = choice
            if choice == nil && result?.score == nil { attempt += 1 }
          }, alternative: picked?.name)
      }
      .onChange(of: changing) {
        if changing {
          scrub = nil
          seek = nil
          correcting = false
        }
      }
      .onChange(of: session.lyricsEnabled) {
        if !session.lyricsEnabled {
          picked = nil
          correcting = false
          reading = false
        }
        hidden = false
      }
      .onDisappear {
        guard session.lyricsEnabled, session.connected,
          session.sequence.snapshot?.song == track.song
        else { return }
        continuity.snapshot = CurrentStage.Snapshot(
          song: track.song, launch: arrived, result: matched == song ? result : nil,
          choice: picked, style: design, cover: sampled, recordTint: recordTint,
          automatic: automatic, failure: failure)
      }
      .task(id: track.song) {
        if let sleeve = session.sequence.change?.sleeve { recordTint = sleeve }
        guard track.source == session.source else { return }
        if sampledSong == track.song && sampled != nil { return }
        var style = StageDesign(song: track.song)
        // A restored reading can predate its cover. Never overwrite it with
        // the opening scene while that image is still on its way.
        if design == nil {
          design = style.playback(reading: nil, local: nil, displayed: nil, revealed: false)
        }
        #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
          if staged {
            if previewArguments.contains("--study-pair")
              || previewArguments.contains("--field-study")
            {
              await LetterView.prepare()
              try? await Task.sleep(for: .milliseconds(120))
              studyStart = uptime()
            }
            sampled = style
            sampledSong = track.song
            return
          }
        #endif
        if let url = track.cover, let sample = try? await CoverDirection.read(url) {
          style.hues = sample.0
          style.contrast = sample.1
        }
        guard !Task.isCancelled else { return }
        sampled = style
        sampledSong = track.song
      }
      .task(
        id: ArtKey(
          song: track.song, cover: sampledSong, score: score?.seed, match: picked?.id,
          automatic: automatic)
      ) {
        guard track.source == session.source else { return }
        let loaded = sampledSong == track.song
        let base = (loaded ? sampled : nil) ?? StageDesign(song: track.song)
        let current = automatic ? score : nil
        @MainActor func present(_ reading: ArtReading?) {
          guard !Task.isCancelled, track.source == session.source else { return }
          design = base.playback(
            reading: current?.reading, local: reading, displayed: design,
            revealed: uptime() - arrived >= 4_300_000 || revealAt != nil)
        }
        guard let current else {
          present(nil)
          return
        }
        // A cover or a language model can finish after the first lyric
        // has already been rendered. Change direction between lines.
        @MainActor func settle() async {
          guard track.playing, let p = position,
            uptime() - (readyAt ?? arrived) > 240_000
          else { return }
          let t = p - Micros(delay * 1000)
          guard let i = current.indices(at: t).first else { return }
          let wait = max(0, current.cues[i].end - t)
          try? await Task.sleep(for: .microseconds(wait))
        }
        let local = try? await LocalDirection.shared.read(current)
        await settle()
        guard !Task.isCancelled else { return }
        present(local)
        guard let local, let refined = await LocalDirection.shared.refine(current, base: local),
          !Task.isCancelled
        else { return }
        await settle()
        if !Task.isCancelled { present(refined) }
      }
      .task(id: Lookup(song: song, attempt: attempt)) {
        #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
          if staged { return }
        #endif
        if let song, matched == song, result != nil, attempt == 0 { return }
        result = nil
        matched = nil
        failure = nil
        guard let song else { return }
        do {
          if attempt > 0 { await LyricSource.library.clear() }
          let found = try await LyricSource.library.lookup(
            song, appID: LyricSource.appID, credits: track.artists)
          try Task.checkCancellation()
          guard session.lyricsEnabled, session.sequence.snapshot?.song == song,
            track.source == session.source
          else { return }
          readyAt = uptime()
          matched = song
          result = found
          if found.score == nil && reading { hidden = false }
        } catch {
          if !Task.isCancelled {
            switch error as? LyricsLibrary.Failure {
            case .instrumental: failure = .instrumental
            case .mismatch: failure = .uncertain
            case .missing, .malformed: failure = .missing
            default: failure = .unavailable
            }
          }
        }
      }
  }
  private struct ArtKey: Equatable {
    let song: Recording
    let cover: Recording?
    let score: UInt8?
    let match: Int?
    let automatic: Bool
  }
  private struct Lookup: Equatable {
    let song: Recording?
    let attempt: Int
  }

  @ViewBuilder private func header(wide: Bool) -> some View {
    if galleryViewer {
      HStack {
        Spacer()
        galleryMore
      }
    } else {
      playerHeader(wide: wide)
    }
  }

  private func playerHeader(wide: Bool) -> some View {
    HStack(spacing: television ? 30 : 12) {
      Button(action: library) {
        HStack(spacing: television ? 22 : 12) {
          Image(systemName: "chevron.left").font(.headline.weight(.medium))
          Jacket(url: track.cover, title: track.song.title, side: television ? 74 : 44)
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: track.song.title).font(.headline)
            Text(verbatim: track.artists).font(.subheadline).opacity(0.77)
            if !wide && !fullscreenWindow { OutputLabel(track: track) }
          }.lineLimit(1).multilineTextAlignment(.leading)
        }.padding(.horizontal, television ? 8 : 5)
      }.outlineStyle().accessibilityLabel("Record shelf").accessibilityValue(
        track.song.title + ", " + track.artists
      )
      .help("Record shelf")
      Spacer(minLength: 0)
      if wide && !fullscreenWindow {
        OutputLabel(track: track).frame(maxWidth: television ? 560 : 255, alignment: .trailing)
      }
    }.shadow(color: .black.opacity(0.48), radius: 8, y: 2)
  }

  @ViewBuilder private var content: some View {
    if changing {
      Spacer(minLength: 0)
      if session.queuedSkip != nil {
        Label(
          session.queuedSkip == .next ? "Next queued" : "Previous queued",
          systemImage: "music.note.list"
        )
        .font(.callout).foregroundStyle(ivory).padding(.bottom, 12)
      }
    } else if !session.lyricsEnabled {
      Spacer()
      VStack(spacing: 14) {
        Text("Show lyrics with your music").font(.title2.bold())
        Text("Look up each song on LRCLIB by title, artist, album and length.")
          .font(.subheadline).opacity(0.83)
        Button("Show lyrics") { session.enableLyrics(true) }.primaryActionStyle()
      }.multilineTextAlignment(.center).padding()
      Spacer()
    } else if plain, let result {
      ScrollView { Text(verbatim: result.text).font(.title2.bold()).lineSpacing(8).padding() }
        .frame(maxWidth: 720)
    } else if following, let score {
      #if os(tvOS)
        Spacer(minLength: 0)
      #else
        TimelineView(.animation(minimumInterval: 1 / 15.0)) { _ in
          LyricScroll(
            score: score, time: (position ?? 0) - Micros(delay * 1000), large: larger,
            motion: motion, accent: brass, canSeek: !readOnly
          ) { send(.seek(max(0, $0 + Micros(delay * 1000)))) }
        }.frame(maxWidth: 730).accessibilityIdentifier("sing-along")
      #endif
    } else {
      Spacer(minLength: 0)
      if score == nil && !options {
        if let failure, !canFindLyrics {
          HStack(spacing: 12) {
            Text(failure.rawValue).font(.subheadline).lineLimit(2)
            if failure != .instrumental {
              Button("Retry") {
                self.failure = nil
                attempt += 1
              }.tabStyle().frame(minHeight: 44)
            }
          }.shadow(radius: 4)
        } else if !galleryViewer && matched == song && result != nil {
          Button("Read unsynced lyrics") { reading = true }.tabStyle().frame(minHeight: 44)
        } else if reading && failure == nil {
          Text("Finding lyrics…").font(.subheadline)
        }
      }
    }
  }

  private func send(_ action: PlaybackCommand) {
    guard !readOnly else { return }
    if changing {
      if action == .previous || action == .next { session.send(action, song: track.song) }
      return
    }
    if !session.canControl {
      settings()
      return
    }
    if case .seek(let target) = action, !session.sending, track.allows(action) {
      seek = PendingSeek(target: target, sent: uptime())
    }
    session.send(action, song: track.song)
  }
  private func key(_ icon: String, _ label: String, _ action: PlaybackCommand, on: Bool = false)
    -> some View
  {
    Button {
      send(action)
    } label: {
      Image(systemName: icon).font(
        .system(size: television ? 34 : galleryViewer ? 16 : 20, weight: .medium)
      )
      .frame(
        width: television ? 58 : galleryViewer ? 38 : 44,
        height: television ? 60 : galleryViewer ? 38 : 44
      )
      .overlay(alignment: .bottom) { if on { Circle().fill(ink).frame(width: 6, height: 6) } }
    }.disabled(
      !track.allows(action)
        || (!television && session.sending && action != .previous && action != .next)
    ).accessibilityLabel(label)
  }

  @ViewBuilder private func utility(_ icon: String, _ name: String, wide: Bool, roomy: Bool)
    -> some View
  {
    if galleryViewer {
      HStack(spacing: 7) {
        Image(systemName: icon).font(.system(size: television ? 30 : 17, weight: .medium)).frame(
          width: television ? 36 : 20)
        if roomy { Text(verbatim: name).font(displayFace(television ? 27 : 14, 630)).lineLimit(1) }
      }
      .padding(.horizontal, roomy ? (television ? 21 : 10) : 0)
      .frame(width: roomy ? nil : television ? 76 : 40, height: television ? 76 : 40)
    } else {
      standardUtility(icon, name, wide: wide, roomy: roomy)
    }
  }

  private func standardUtility(_ icon: String, _ name: String, wide: Bool, roomy: Bool) -> some View
  {
    let width: CGFloat = television ? 132 : wide ? 68 : roomy ? 50 : 44
    return VStack(spacing: television ? 5 : 3) {
      Image(systemName: icon)
        .font(.system(size: television ? 29 : 18, weight: .medium))
        .frame(height: television ? 32 : 21)
      if roomy {
        Text(verbatim: name)
          .font(.system(size: television ? 21 : 11, weight: .medium))
          .lineLimit(1).minimumScaleFactor(0.92)
      }
    }
    .frame(width: width, height: television ? 78 : 44)
    .contentTransition(motion ? .opacity : .identity)
    .contentShape(Capsule())
  }

  private func viewButton(wide: Bool, roomy: Bool) -> some View {
    Button(action: nextMode) {
      utility(mode.icon, mode.rawValue, wide: wide, roomy: roomy)
        .contentTransition(galleryViewer && motion ? .opacity : .identity)
    }
    #if os(tvOS)
      .focused($focus, equals: .view)
    #endif
    .accessibilityLabel("View · " + mode.rawValue)
    .accessibilityHint(reading ? "Return to the stage" : "Switch to " + mode.next.rawValue)
    .help(reading ? "Return to " + mode.rawValue : "Switch to " + mode.next.rawValue)
  }
  private func lyricsButton(wide: Bool, roomy: Bool) -> some View {
    let search = canFindLyrics
    let selected = reading && !search
    return Button {
      if search {
        correcting = true
      } else if session.lyricsEnabled {
        lyricTools = true
        options = true
      } else {
        settings()
      }
    } label: {
      utility(
        search ? "text.magnifyingglass" : selected ? "quote.bubble.fill" : "quote.bubble",
        search ? "Find lyrics" : "Lyrics", wide: wide, roomy: roomy
      )
      .background(
        selected ? brass.opacity(0.21) : .clear,
        in: RoundedRectangle(cornerRadius: television ? 38 : 17))
    }.accessibilityLabel(search ? "Find synced lyrics" : "Lyrics")
      .accessibilityAddTraits(selected ? .isSelected : [])
      .help(
        search
          ? "Choose a version with synced lyrics."
          : "Sing along, adjust timing or find another version"
      )
      #if os(tvOS)
        .focused($focus, equals: .lyrics)
      #endif
  }
  private func expand(wide: Bool, roomy: Bool) -> some View {
    Button(action: enterFocus) {
      utility("arrow.up.left.and.arrow.down.right", "Focus", wide: wide, roomy: roomy)
    }
    #if os(tvOS)
      .focused($focus, equals: .expand)
    #endif
    .disabled(!canHide).accessibilityLabel("Hide controls").help(
      "Hide controls · Tap the stage to restore")
  }
  private func moreButton(wide: Bool, roomy: Bool) -> some View {
    Button {
      lyricTools = false
      options = true
    } label: {
      utility("ellipsis", "More", wide: wide, roomy: roomy)
    }
    #if os(tvOS)
      .focused($focus, equals: .more)
    #endif
    .accessibilityLabel("Playback options").accessibilityHint("Shuffle, repeat and settings")
    .help("Playback options")
  }

  @ViewBuilder private func playbackKeys(wide: Bool) -> some View {
    if !readOnly {
      key("backward.end.fill", "Previous", .previous)
        #if os(tvOS)
          .focused($focus, equals: .previous)
        #endif
      #if os(macOS)
        let side: CGFloat = 36
      #else
        let side: CGFloat = television ? 78 : 46
      #endif
      Button {
        send(playCommand)
      } label: {
        Image(systemName: track.playing ? "pause.fill" : "play.fill")
          .font(television ? .system(size: 33, weight: .bold) : .system(size: 17, weight: .bold))
          .frame(width: side, height: side)
          #if !os(tvOS)
            .foregroundStyle(paper)
          #endif
      }
      #if os(tvOS)
        .focused($focus, equals: .play)
      #else
        .buttonStyle(GalleryButtonStyle(.play))
      #endif
      .accessibilityLabel(track.playing ? "Pause" : "Play")
      .disabled(!track.allows(playCommand) || (!television && session.sending))
      key("forward.end.fill", "Next", .next)
        #if os(tvOS)
          .focused($focus, equals: .next)
        #endif
    }
  }

  private var galleryMore: some View {
    GalleryMore(hint: "Focus, mode, lyrics and advanced settings") {
      page = .main
      options = true
    }
    #if os(macOS)
      .onHover { overTools = $0 }.onDisappear { overTools = false }
    #elseif os(tvOS)
      .focused($focus, equals: .more)
    #endif
  }

  private var artLabel: some View {
    let pair = performance(at: position ?? 0).pair
    let caption = mode == .world ? pair.world.name : pair.gallery.plate.name
    return GalleryCaption(
      title: caption, number: pair.id + 1, count: ScenePair.all.count
    )
    .opacity(changing ? 0 : 1).accessibilityHidden(changing)
    .contentTransition(motion ? .opacity : .identity)
    .animation(motion ? .easeInOut(duration: 0.3) : nil, value: caption)
    .help(caption)
  }

  private var galleryClock: some View {
    let seeking: FollowPosition.Seek? =
      readOnly || !session.canControl || television
      ? nil
      : .init(
        value: $scrub, enabled: track.allows(.seek(0)) && !session.sending && !changing,
        commit: { send(.seek($0)) })
    return FollowPosition(
      track: track, motion: motion, recordVisible: recordVisible && !reading,
      seeking: seeking
    ) { position }
    .opacity(changing ? 0 : 1).accessibilityHidden(changing).allowsHitTesting(!changing)
    #if os(macOS)
      .onHover { overTrack = $0 }.onDisappear { overTrack = false }
    #endif
  }

  private var galleryTransport: some View {
    HStack(spacing: television ? 22 : 10) { playbackKeys(wide: true) }
      .fixedSize().transportStyle()
      #if os(macOS)
        .onHover { overTransport = $0 }.onDisappear { overTransport = false }
      #endif
  }

  private var galleryBar: some View {
    VStack(spacing: television ? 12 : 5) {
      galleryClock.frame(maxWidth: television ? 620 : 390)
      if !readOnly { galleryTransport }
    }
    .frame(maxWidth: .infinity)
    .transportStyle()
    .shadow(color: .black.opacity(0.52), radius: 4, y: 1)
  }

  // The root stays anchored to More while the detail opens toward the
  // artwork. Moving between rows never moves the target under the pointer.
  private var galleryPanel: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.opacity(0.30).ignoresSafeArea()
        .onTapGesture { options = false }.accessibilityHidden(true)
      HStack(alignment: .top, spacing: television ? 18 : 8) {
        #if !os(iOS)
          if page != .main {
            menuSurface {
              if page == .modes { galleryModes } else { galleryLyrics }
            }
            .frame(width: television ? 562 : 304)
            .padding(.top, television ? 78 : 44)
            .transition(.opacity)
          }
        #endif
        menuSurface {
          #if os(iOS)
            switch page {
            case .main: menuHome
            case .modes: galleryModes
            case .lyrics: galleryLyrics
            }
          #else
            menuHome
          #endif
        }
        .frame(maxWidth: television ? 570 : 330)
      }
      .padding(.horizontal, television ? 36 : 14)
      .padding(.vertical, television ? 24 : 10)
      .accessibilityElement(children: .contain)
      .accessibilityAction(.escape) {
        if page != .main { page = .main } else { options = false }
      }
      .animation(motion ? .easeOut(duration: 0.14) : nil, value: page)
    }
    .transition(.opacity)
  }

  private func menuSurface<Items: View>(@ViewBuilder items: () -> Items) -> some View {
    let card = RoundedRectangle(cornerRadius: television ? 34 : 22, style: .continuous)
    let rows = VStack(alignment: .leading, spacing: 2, content: items)
      .padding(television ? 20 : 11)
    return ViewThatFits(in: .vertical) {
      rows.fixedSize(horizontal: false, vertical: true)
      ScrollView { rows }
    }
    .foregroundStyle(ink).tint(ink).preferredColorScheme(.dark)
    .background(.regularMaterial, in: card)
    .clipShape(card)
    .overlay(card.strokeBorder(ink.opacity(0.16), lineWidth: 1).allowsHitTesting(false))
    .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
    #if os(tvOS)
      .focusSection()
    #endif
  }

  private func shortcut(_ text: String) -> String? {
    #if os(macOS)
      text
    #else
      nil
    #endif
  }

  #if os(tvOS)
    private var initialMenuFocus: Focus { canHide ? .enterFocus : .mode }
  #endif

  private func enterPage(_ selection: MenuPage) {
    page = selection
    #if os(tvOS)
      if selection == .modes {
        focus = .choice(mode)
      } else {
        focus = reading || score != nil || matched == song && result != nil ? .sing : .find
      }
    #endif
  }

  @ViewBuilder private var menuHome: some View {
    HStack {
      artLabel.frame(maxWidth: .infinity, alignment: .leading)
      #if os(iOS)
        Button { options = false } label: {
          Image(systemName: "xmark").font(.system(size: 14, weight: .medium))
        }.transportStyle().accessibilityLabel("Done")
      #endif
    }
    .padding(.leading, television ? 20 : 10)
    .padding(.vertical, television ? 10 : 6)
    Divider().padding(.vertical, 4)
    if canHide {
      GalleryMenuItem(
        label: "Focus", icon: "arrow.up.left.and.arrow.down.right", action: enterFocus
      )
      .accessibilityHint("Show the artwork full screen without controls")
      .help("Full screen without controls. Click to show controls. Press Escape to exit full screen.")
      #if os(macOS)
        .onHover { if $0 { page = .main } }
      #elseif os(tvOS)
        .focused($focus, equals: .enterFocus)
      #endif
    }
    GalleryMenuItem(
      label: "Mode", icon: mode.icon, detail: mode.rawValue,
      submenu: true, previewed: page == .modes
    ) { enterPage(.modes) }
    #if os(macOS)
      .onHover { if $0 { page = .modes } }
    #elseif os(tvOS)
      .focused($focus, equals: .mode)
      .onMoveCommand { if $0 == .left { enterPage(.modes) } }
    #endif
    GalleryMenuItem(
      label: "Lyrics", icon: "quote.bubble",
      detail: canFindLyrics ? "Find lyrics" : reading ? "Reading" : nil, submenu: true,
      previewed: page == .lyrics
    ) { enterPage(.lyrics) }
    #if os(macOS)
      .onHover { if $0 { page = .lyrics } }
    #elseif os(tvOS)
      .focused($focus, equals: .lyrics)
      .onMoveCommand { if $0 == .left { enterPage(.lyrics) } }
    #endif
    VStack(spacing: 2) {
      if !readOnly {
        Divider().padding(.vertical, 4)
        GalleryMenuItem(label: "Go to playlists", icon: "music.note.list", detail: shortcut("⌘2")) {
          options = false
          library()
        }
        #if os(tvOS)
          .focused($focus, equals: .playlists)
        #endif
        GalleryMenuItem(
          label: "Playing on", icon: "hifispeaker.2",
          detail: SpeakerName.display(track.device, type: track.deviceType)
        ) {
          options = false
          devices = true
        }
        .accessibilityHint("Choose where new songs start")
        #if os(tvOS)
          .focused($focus, equals: .output)
        #endif
        GalleryMenuItem(
          label: "Shuffle", icon: "shuffle", detail: track.shuffle ? "On" : "Off"
        ) { send(.shuffle(!track.shuffle)) }
        .disabled(!track.allows(.shuffle(!track.shuffle)) || session.sending || changing)
        #if os(tvOS)
          .focused($focus, equals: .shuffle)
        #endif
        GalleryMenuItem(
          label: "Repeat", icon: track.repeatMode == .track ? "repeat.1" : "repeat",
          detail: track.repeatMode == .off ? "Off" : track.repeatMode == .track ? "One" : "All"
        ) { send(.repeatMode(track.repeatMode.next)) }
        .disabled(!track.allows(.repeatMode(track.repeatMode.next)) || session.sending || changing)
        #if os(tvOS)
          .focused($focus, equals: .loop)
        #endif
      }
      #if !os(tvOS)
        if session.lyricsEnabled {
          Divider().padding(.vertical, 4)
          DisplayControls(playback: session, options: $options, hidden: $hidden)
        }
      #endif
      Divider().padding(.vertical, 4)
      GalleryMenuItem(label: "Advanced Settings", icon: "gearshape", detail: shortcut("⌘,")) {
        options = false
        settings()
      }
      #if os(tvOS)
        .focused($focus, equals: .advanced)
      #endif
    }
    #if os(macOS)
      .onHover { if $0 { page = .main } }
    #endif
  }

  @ViewBuilder private func sectionHeader(_ title: String) -> some View {
    #if os(iOS)
      GalleryMenuItem(label: title, icon: "chevron.left") { page = .main }
        .accessibilityLabel("Back to More")
    #else
      Text(verbatim: title)
        .font(.system(size: television ? 26 : 14, weight: .semibold))
        .foregroundStyle(ink.opacity(0.72))
        .padding(.horizontal, television ? 20 : 10)
        .padding(.vertical, television ? 14 : 7)
        .accessibilityAddTraits(.isHeader)
    #endif
    Divider().padding(.vertical, 4)
  }

  @ViewBuilder private var galleryModes: some View {
    sectionHeader("Mode")
    ForEach([RoomMode.world, .midnight, .gallery], id: \.self) { choice in
      GalleryMenuItem(label: choice.rawValue, icon: choice.icon, selected: choice == mode) {
        choose(choice)
      }
      #if os(tvOS)
        .focused($focus, equals: .choice(choice))
      #endif
    }
  }

  @ViewBuilder private var galleryLyrics: some View {
    sectionHeader("Lyrics")
    if !session.lyricsEnabled {
      GalleryMenuItem(label: "Show lyrics", icon: "quote.bubble") {
        session.enableLyrics(true)
      }
      #if os(tvOS)
        .focused($focus, equals: .find)
      #endif
    } else {
      if reading || score != nil || (matched == song && result != nil) {
        GalleryMenuItem(
          label: reading ? "Show artwork" : score == nil ? "Read lyrics" : "Sing along",
          icon: reading ? "photo.artframe" : "text.alignleft"
        ) {
          reading.toggle()
          options = false
        }
        #if os(tvOS)
          .focused($focus, equals: .sing)
        #endif
      }
      if score != nil {
        HStack {
          Text("Lyrics timing")
          Spacer()
          Text(offsetText).monospacedDigit().foregroundStyle(brass)
        }.font(.system(size: television ? 25 : 14, weight: .medium))
          .padding(.horizontal, 10).padding(.top, 9)
        HStack(spacing: 4) {
          Button {
            adjust(delay - 100)
          } label: {
            Text("Earlier").frame(maxWidth: .infinity, minHeight: 38)
          }
          Button {
            adjust(nil)
          } label: {
            Text("Reset").frame(maxWidth: .infinity, minHeight: 38)
          }.disabled(delay == 0)
          Button {
            adjust(delay + 100)
          } label: {
            Text("Later").frame(maxWidth: .infinity, minHeight: 38)
          }
        }
        .galleryRowStyle().font(.system(size: television ? 26 : 15, weight: .medium))
        Divider().padding(.vertical, 4)
      } else if let failure {
        Text(failure.rawValue).font(.system(size: television ? 25 : 14)).foregroundStyle(
          ink.opacity(0.74)
        )
        .padding(.horizontal, 10).padding(.vertical, 5)
      }
      GalleryMenuItem(
        label: score == nil ? "Find lyrics" : "Choose another recording…",
        icon: "text.magnifyingglass"
      ) {
        options = false
        correcting = true
      }
      #if os(tvOS)
        .focused($focus, equals: .find)
      #endif
    }
  }

  private func bar(wide: Bool, roomy: Bool) -> some View {
    let gap: CGFloat = television ? 24 : wide ? 8 : 0
    return HStack(spacing: gap) {
      HStack(spacing: gap) {
        viewButton(wide: wide, roomy: roomy)
        lyricsButton(wide: wide, roomy: roomy)
      }.frame(maxWidth: .infinity, alignment: .leading)
      playbackKeys(wide: wide)
      HStack(spacing: gap) {
        moreButton(wide: wide, roomy: roomy)
        expand(wide: wide, roomy: roomy)
      }.frame(maxWidth: .infinity, alignment: .trailing)
    }.font(.system(size: television ? 32 : 18, weight: .medium))
      .padding(.horizontal, television ? 28 : wide ? 17 : roomy ? 5 : 0)
      .padding(.vertical, television ? 14 : wide ? 9 : 7)
      .crystal(Capsule())
  }
  private var offsetText: String {
    if delay == 0 { return "On time" }
    return String(format: "%.1f s ", Double(abs(delay)) / 1000) + (delay < 0 ? "earlier" : "later")
  }
  private func controls(wide: Bool, roomy: Bool) -> some View {
    VStack(spacing: television ? 12 : 2) {
      #if !os(tvOS)
        if !lyricTools && session.lyricsEnabled {
          DisplayControls(playback: session, options: $options, hidden: $hidden)
          Divider().overlay(ivory.opacity(0.18))
        }
      #endif
      if lyricTools && score != nil {
        HStack(spacing: television ? 30 : wide ? 16 : 0) {
          Button {
            adjust(delay - 100)
          } label: {
            Label("Earlier", systemImage: "minus").frame(minWidth: 72, minHeight: 44)
          }.tabStyle().accessibilityLabel("Earlier")
          Spacer(minLength: 0)
          VStack(spacing: 2) {
            Text("Lyrics timing").font(.subheadline.weight(.semibold))
            Text(offsetText).monospacedDigit().foregroundStyle(brass).font(.callout)
          }.accessibilityElement(children: .combine)
          Spacer(minLength: 0)
          Button {
            adjust(delay + 100)
          } label: {
            Label("Later", systemImage: "plus").frame(minWidth: 72, minHeight: 44)
          }.tabStyle().accessibilityLabel("Later")
          if wide {
            Button("Reset") { adjust(nil) }.tabStyle()
          } else {
            Button {
              adjust(nil)
            } label: {
              Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
            }.tabStyle().accessibilityLabel("Reset").disabled(delay == 0)
          }
        }.lineLimit(1).minimumScaleFactor(0.7)
      }
      HStack(spacing: television ? 14 : wide ? 16 : 3) {
        if lyricTools {
          if score != nil || plain || result != nil {
            Button(reading ? "Show art" : score != nil ? "Sing along" : "Read lyrics") {
              reading.toggle()
              if plain { hidden = false }
              options = false
            }.tabStyle().frame(minHeight: 44)
              #if os(tvOS)
                .focused($focus, equals: .sing)
              #endif
          }
          Spacer(minLength: 2)
          Button {
            correcting = true
          } label: {
            if wide || roomy {
              Text("Wrong lyrics?")
            } else {
              Image(systemName: "text.badge.checkmark").frame(width: 44, height: 44)
            }
          }.tabStyle().accessibilityLabel("Wrong lyrics?").help("Choose another recording")
            #if os(tvOS)
              .focused($focus, equals: .find)
            #endif
          if !wide { Spacer(minLength: 3) }
        } else {
          if !readOnly {
            key("shuffle", "Shuffle", .shuffle(!track.shuffle), on: track.shuffle)
              .accessibilityValue(track.shuffle ? "On" : "Off")
            key(
              track.repeatMode == .track ? "repeat.1" : "repeat", "Repeat",
              .repeatMode(track.repeatMode.next), on: track.repeatMode != .off
            )
            .accessibilityValue(
              track.repeatMode == .off ? "Off" : track.repeatMode == .track ? "One" : "All")
            if television || (session.isApple && (wide || roomy)) {
              key("gobackward.10", "Back ten seconds", .seek(max(0, (position ?? 0) - 10_000_000)))
              key(
                "goforward.10", "Forward ten seconds",
                .seek(min(track.song.duration, (position ?? 0) + 10_000_000)))
            }
          }
          Spacer(minLength: 0)
          Button {
            options = false
            settings()
          } label: {
            Image(systemName: "gearshape").frame(width: 44, height: 44)
          }
          .accessibilityLabel("Settings").help("Settings")
          #if os(tvOS)
            .focused($focus, equals: .advanced)
          #endif
        }
        #if !os(tvOS)
          Button("Done") { options = false }
            .tabStyle().frame(minWidth: 44, minHeight: 44)
        #endif
      }
    }.font(television ? .system(size: 28, weight: .medium) : .subheadline.weight(.medium))
      .lineLimit(1).minimumScaleFactor(0.75)
      .padding(.horizontal, television ? 38 : wide ? 25 : 10)
      .padding(.vertical, television ? 16 : 8)
      .crystal(RoundedRectangle(cornerRadius: television ? 56 : 28))
  }
  private func transport(wide: Bool, compact: Bool, roomy: Bool) -> some View {
    VStack(spacing: compact ? 0 : 8) {
      #if os(tvOS)
        if !options {
          Text(focusHint).font(.system(size: 24, weight: .medium))
            .shadow(color: .black, radius: 5).foregroundStyle(ivory)
            .frame(height: 30).accessibilityHidden(true)
        }
      #endif
      if options {
        controls(wide: wide, roomy: roomy)
      } else {
        if !compact && !readOnly {
          TimelineView(.animation(minimumInterval: 0.15)) { _ in
            let value = min(track.song.duration, max(0, position ?? 0))
            HStack(spacing: 12) {
              Text(clock(value))
              #if os(tvOS)
                ProgressView(value: Double(value), total: Double(track.song.duration))
              #else
                Slider(
                  value: Binding(get: { Double(value) }, set: { scrub = $0 }),
                  in: 0...Double(track.song.duration)
                ) { editing in
                  if !editing, let scrub {
                    send(.seek(Micros(scrub)))
                    self.scrub = nil
                  }
                }.disabled(!track.allows(.seek(0)) || session.sending).accessibilityLabel(
                  "Playback position")
              #endif
              Text(clock(track.song.duration))
            }.font(.caption.monospacedDigit()).opacity(0.8)
          }.opacity(changing ? 0 : 1).allowsHitTesting(!changing).accessibilityHidden(changing)
        }
        bar(wide: wide, roomy: roomy)
      }
    }.frame(maxWidth: television ? 1220 : readOnly ? 540 : 660)
      .animation(motion ? .smooth(duration: 0.27) : nil, value: options)
  }
  #if os(tvOS)
    private var focusHint: String {
      switch focus {
      case .view:
        reading ? "Return to " + mode.rawValue : "Switch to " + mode.next.rawValue
      case .lyrics: "Sing along  ·  Timing  ·  Wrong lyrics?"
      case .expand: "Hide controls  ·  Select to bring them back"
      case .more:
        "Shuffle  ·  Repeat  ·  Settings"
      case .previous: "Previous"
      case .next: "Next"
      default: ""
      }
    }
  #endif
  private func clock(_ value: Micros) -> String {
    let t = max(0, value / 1_000_000)
    return String(format: "%lld:%02lld", t / 60, t % 60)
  }
}

struct OutputLabel: View {
  let track: PlayingTrack
  var concise = false
  private var icon: String {
    switch track.deviceType.lowercased() {
    case "music": "music.note"
    case "smartphone": "iphone"
    case "computer": "desktopcomputer"
    case "tv", "stb": "tv"
    case "tablet": "ipad"
    default: "hifispeaker.fill"
    }
  }
  var body: some View {
    HStack(spacing: television ? 12 : 6) {
      Image(systemName: icon).accessibilityHidden(true)
      Text(
        verbatim: concise
          ? SpeakerName.display(track.device, type: track.deviceType) : track.compactOutput
      )
      .lineLimit(1).minimumScaleFactor(0.77)
    }
    .font(television ? .system(size: 27, weight: .medium) : .subheadline.weight(.medium))
    .foregroundStyle(concise ? ink.opacity(0.86) : seaGlass)
    .shadow(color: .black.opacity(0.48), radius: 4)
    .accessibilityElement(children: .ignore).accessibilityLabel(track.compactOutput)
    .help(track.compactOutput)
  }
}
