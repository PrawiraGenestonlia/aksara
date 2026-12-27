import AksaraKit
import SwiftUI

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
    let failure: String?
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
  @State private var failure: String?
  @State private var attempt = 0
  @Binding var hidden: Bool
  @Binding var options: Bool
  @Environment(\.playerWindowFullscreen) private var fullscreenWindow
  @State private var readyAt: Micros?
  private var changing: Bool { session.changing }
  #if os(tvOS)
    @FocusState private var focus: Focus?
    private enum Focus: Hashable {
      case stage, expand, play, more, close, previous, next, view, lyrics, sing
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
  @State private var lyricTools = false
  @State private var arrived = uptime()
  @State private var revealAt: Micros?
  @State private var picked: LyricsLibrary.Alternative?
  @State private var calibration = Calibration(
    UserDefaults.standard.data(forKey: "calibration") ?? Data())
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
    UserDefaults.standard.set(calibration.data, forKey: "calibration")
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
      if session.proof {
        if previewArguments.contains("--field-study") { return ScenePreview.fieldStudy }
        if previewArguments.contains("--study-pair") { return ScenePreview.study }
        if track.song.title == "Cerulean" { return sea }
        if previewArguments.contains("--rest") { return ScenePreview.intermission }
        if previewArguments.contains("--intro") { return opening }
        return previewArguments.contains("--tour") ? ScenePreview.sample : previewScore
      }
    #endif
    guard session.lyricsEnabled else { return nil }
    return picked?.result.score ?? (matched == track.song ? result?.score : nil)
  }
  private var position: Micros? {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if session.proof {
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
      guard session.lyricsEnabled else { return nil }
      var feed = StageFeed(
        song: track.song, score: score, style: performance(at: position ?? 0), mode: mode,
        shift: Micros(delay * 1000), arrived: arrived, revealed: revealAt, still: !motion,
        larger: larger, reading: reading)
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if session.proof { feed.rehearsal = studyStart ?? previewStart }
      #endif
      return feed
    }
  #else
    private var projectionOnly: Bool { false }
  #endif
  private var song: Recording? {
    session.lyricsEnabled && track.source == .spotify ? track.song : nil
  }
  private var playCommand: PlaybackCommand { track.playing ? .pause : .play }
  private var motion: Bool { !reduce && !still }

  private var following: Bool { reading && score != nil }
  private var plain: Bool { reading && result != nil && matched == song && score == nil }
  private var canHide: Bool { session.isApple || (session.lyricsEnabled && !plain) }
  private var introOnly: Bool { score == nil && session.lyricsEnabled && !plain }
  private func showStage() {
    if options { options = false } else if hidden || canHide { hidden.toggle() }
  }
  /// The Apple Music surface is a transport with a vinyl position indicator.
  /// It has no lyric lookup, artwork analysis or projected stage.
  private var turntable: some View {
    let swap = session.sequence.change
    return TimelineView(
      .animation(minimumInterval: motion && (track.playing || swap != nil) ? 1 / 30.0 : 0.25)
    ) { _ in
      let host = uptime()
      ZStack {
        RecordWall()
        Instrumental(
          track: track, position: position ?? 0, visibility: 1, still: !motion, lowLight: false,
          controls: !hidden, exchange: RecordMotion(swap, at: host, still: !motion),
          outgoing: swap?.outgoing, sleeve: swap?.sleeve ?? recordTint, waiting: changing)
      }
    }
  }

  @ViewBuilder private var performanceLayer: some View {
    Group {
      if session.isApple { turntable } else { lyricStage }
    }
    .ignoresSafeArea()
    #if os(tvOS)
      .contentShape(Rectangle()).focusable(hidden).focusEffectDisabled()
      .focused($focus, equals: .stage)
      .onTapGesture { if hidden { hidden = false } }
      .onMoveCommand { direction in
        if hidden && (direction == .down || direction == .up) { hidden = false }
      }
      .accessibilityHint(hidden ? "Select to show controls" : "")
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
      let chrome = !hidden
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
            larger: larger, design: style, controls: !hidden,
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
            exchange: exchange, waiting: waiting || leaving, controls: !hidden, change: zoom)
        } else if show > 0 {
          RecordWall().opacity(show * (mode == .midnight ? 0.28 : 0.84))
          Instrumental(
            track: track, position: now ?? 0, visibility: show, still: !motion,
            lowLight: mode == .midnight, controls: !hidden, exchange: exchange,
            outgoing: swap?.outgoing, sleeve: swap?.sleeve ?? recordTint, waiting: waiting)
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
    }
  }

  var body: some View {
    GeometryReader { box in
      let wide = box.size.width > 620
      let compact = box.size.height < 460
      ZStack {
        if !projectionOnly { performanceLayer }
        if !hidden && !projectionOnly {
          VStack(spacing: compact ? 3 : 10) {
            header(wide: wide)
              .opacity(changing ? 0 : 1).accessibilityHidden(changing).allowsHitTesting(!changing)
              #if os(tvOS)
                .focusSection()
              #endif
            content
            transport(wide: wide, compact: compact, roomy: box.size.width >= 370)
              #if os(tvOS)
                .focusSection()
              #endif
          }.padding(.horizontal, television ? 70 : wide ? 34 : box.size.width < 332 ? 3 : 10)
            .padding(.vertical, television ? 36 : compact ? 4 : 12)
            .transition(motion ? .opacity.combined(with: .offset(y: 8)) : .identity)
        }
      }
      .animation(motion ? .easeOut(duration: 0.22) : nil, value: hidden)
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
          if options { options = false } else if hidden { hidden = false } else { library() }
        }
        .onPlayPauseCommand { send(playCommand) }
        .onChange(of: hidden) { focus = hidden ? .stage : .expand }
        .onChange(of: options) {
          focus =
            options ? (lyricTools && score != nil ? .sing : .close) : (lyricTools ? .lyrics : .more)
        }
        .onAppear {
          if hidden {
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
        .buttonStyle(TouchDown())
      #endif
      .theater($correcting) {
        RecordingPicker(track: track, use: { picked = $0 }, alternative: picked?.name)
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
        guard !session.isApple, track.source == .spotify else { return }
        if sampledSong == track.song && sampled != nil { return }
        var style = StageDesign(song: track.song)
        style.select(nil, avoiding: [])
        design = style
        #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
          if session.proof {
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
        guard !session.isApple, track.source == .spotify else { return }
        let loaded = sampledSong == track.song
        let base = (loaded ? sampled : nil) ?? StageDesign(song: track.song)
        let current = score
        @MainActor func present(_ reading: ArtReading?) {
          var style = base
          if let reading { style.interpret(reading) }
          // A late lookup may tune the performance, but it cannot swap the
          // set after the record leaves. This also covers an early mode tap.
          let revealed = uptime() - arrived >= 4_300_000 || revealAt != nil
          let refining = reading != nil && design?.analysis?.identity == reading?.identity
          if let locked = design, revealed || refining {
            let modelUpdate = refining && locked.analysis?.source != reading?.source
            style.preserveSet(locked, lighting: revealed || modelUpdate)
            if current != nil { ArtHistory.shared.remember(style) }
          } else if let current {
            ArtHistory.shared.select(&style, reading: current.reading)
          } else {
            style.select(nil, avoiding: [])
          }
          // Once a local reading has placed the scene, a slower model may
          // refine mood and motion without repainting the set.
          design = style
        }
        guard automatic, let current else {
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
          if session.proof { return }
        #endif
        if let song, matched == song, result != nil, attempt == 0 { return }
        result = nil
        matched = nil
        failure = nil
        guard let song else { return }
        do {
          if attempt > 0 { await LyricsLibrary.shared.clear() }
          let appID = Bundle.main.object(forInfoDictionaryKey: "AksaraLyricsAppID") as? String ?? ""
          let found = try await LyricsLibrary.shared.lookup(song, appID: appID)
          try Task.checkCancellation()
          readyAt = uptime()
          matched = song
          result = found
          if found.score == nil && reading { hidden = false }
        } catch {
          if !Task.isCancelled {
            switch error as? LyricsLibrary.Failure {
            case .instrumental: failure = "Instrumental"
            case .missing, .mismatch, .malformed: failure = "No synced lyrics for this recording"
            default: failure = "Couldn’t load lyrics"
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

  private func header(wide: Bool) -> some View {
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
    } else if session.isApple {
      Spacer(minLength: 0)
    } else if !session.lyricsEnabled {
      Spacer()
      VStack(spacing: 14) {
        Text("Show lyrics with your music").font(.title2.bold())
        Text("Look up each song on LRCLIB by title, artist, album and length.")
          .font(.subheadline).opacity(0.83)
        Button("Show lyrics") { session.spotify.enableLyrics(true) }.primaryActionStyle()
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
            motion: motion, accent: brass
          ) { send(.seek(max(0, $0 + Micros(delay * 1000)))) }
        }.frame(maxWidth: 730)
      #endif
    } else {
      Spacer(minLength: 0)
      if score == nil && !options {
        if let failure {
          HStack(spacing: 12) {
            Text(failure).font(.subheadline).lineLimit(2)
            if failure != "Instrumental" {
              Button("Retry") {
                self.failure = nil
                attempt += 1
              }.tabStyle().frame(minHeight: 44)
            }
          }.shadow(radius: 4)
        } else if matched == song && result != nil {
          Button("Read unsynced lyrics") { reading = true }.tabStyle().frame(minHeight: 44)
        } else if reading {
          Text("Finding lyrics…").font(.subheadline)
        }
      }
    }
  }

  private func send(_ action: PlaybackCommand) {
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
      Image(systemName: icon).font(.system(size: television ? 34 : 20, weight: .medium))
        .frame(width: television ? 58 : 44, height: television ? 60 : 44)
        .opacity(track.allows(action) ? 1 : 0.3)
        .overlay(alignment: .bottom) { if on { Circle().fill(ink).frame(width: 6, height: 6) } }
    }.disabled(
      !track.allows(action)
        || (!television && session.sending && action != .previous && action != .next)
    ).accessibilityLabel(label)
  }

  private func utility(_ icon: String, _ name: String, wide: Bool, roomy: Bool) -> some View {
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
    }
    #if os(tvOS)
      .focused($focus, equals: .view)
    #endif
    .accessibilityLabel("View · " + mode.rawValue)
    .accessibilityHint(reading ? "Return to the stage" : "Switch to " + mode.next.rawValue)
    .help(reading ? "Return to " + mode.rawValue : "Switch to " + mode.next.rawValue)
  }
  private func lyricsButton(wide: Bool, roomy: Bool) -> some View {
    Button {
      if session.lyricsEnabled {
        lyricTools = true
        options = true
      } else {
        settings()
      }
    } label: {
      utility(reading ? "quote.bubble.fill" : "quote.bubble", "Lyrics", wide: wide, roomy: roomy)
        .background(
          reading ? brass.opacity(0.21) : .clear,
          in: RoundedRectangle(cornerRadius: television ? 38 : 17))
    }.accessibilityLabel("Lyrics").accessibilityAddTraits(reading ? .isSelected : [])
      .help("Sing along, adjust timing or find another version")
      #if os(tvOS)
        .focused($focus, equals: .lyrics)
      #endif
  }
  private func expand(wide: Bool, roomy: Bool) -> some View {
    Button {
      options = false
      hidden = true
    } label: {
      utility("arrow.up.left.and.arrow.down.right", "Focus", wide: wide, roomy: roomy)
    }
    #if os(tvOS)
      .focused($focus, equals: .expand)
    #endif
    .disabled(!canHide).accessibilityLabel("Hide controls").help(
      "Hide controls · Tap the stage to restore")
  }
  private func bar(wide: Bool, roomy: Bool) -> some View {
    let gap: CGFloat = television ? 24 : wide ? 8 : 0
    return HStack(spacing: gap) {
      HStack(spacing: gap) {
        if session.isApple {
          key("shuffle", "Shuffle", .shuffle(!track.shuffle), on: track.shuffle)
            #if os(tvOS)
              .focused($focus, equals: .view)
            #endif
          key(
            track.repeatMode == .track ? "repeat.1" : "repeat", "Repeat",
            .repeatMode(track.repeatMode.next), on: track.repeatMode != .off
          )
          .accessibilityValue(
            track.repeatMode == .off ? "Off" : track.repeatMode == .track ? "One" : "All"
          )
          #if os(tvOS)
            .focused($focus, equals: .lyrics)
          #endif
        } else {
          viewButton(wide: wide, roomy: roomy)
          lyricsButton(wide: wide, roomy: roomy)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      key("backward.end.fill", "Previous", .previous)
        #if os(tvOS)
          .focused($focus, equals: .previous)
        #endif
      Button {
        send(playCommand)
      } label: {
        Image(systemName: track.playing ? "pause.fill" : "play.fill").font(.title2.bold())
          .frame(width: television ? 78 : wide ? 54 : 46, height: television ? 78 : wide ? 54 : 46)
          #if !os(tvOS)
            .foregroundStyle(paper).background(ink, in: Circle())
          #endif
      }
      #if os(tvOS)
        .focused($focus, equals: .play)
      #endif
      .accessibilityLabel(track.playing ? "Pause" : "Play")
      .disabled(!track.allows(playCommand) || (!television && session.sending))
      key("forward.end.fill", "Next", .next)
        #if os(tvOS)
          .focused($focus, equals: .next)
        #endif
      HStack(spacing: gap) {
        Button {
          lyricTools = false
          options = true
        } label: {
          utility("ellipsis", "More", wide: wide, roomy: roomy)
        }
        #if os(tvOS)
          .focused($focus, equals: .more)
        #endif
        .accessibilityLabel("Playback options").accessibilityHint(
          session.isApple ? "Skip ten seconds and settings" : "Shuffle, repeat and settings"
        )
        .help("Playback options")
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
          DisplayControls(spotify: session.spotify, options: $options, hidden: $hidden)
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
          if !wide { Spacer(minLength: 3) }
        } else {
          if !session.isApple {
            key("shuffle", "Shuffle", .shuffle(!track.shuffle), on: track.shuffle)
            key(
              track.repeatMode == .track ? "repeat.1" : "repeat", "Repeat",
              .repeatMode(track.repeatMode.next), on: track.repeatMode != .off)
          }
          if session.isApple || television {
            key("gobackward.10", "Back ten seconds", .seek(max(0, (position ?? 0) - 10_000_000)))
            key(
              "goforward.10", "Forward ten seconds",
              .seek(min(track.song.duration, (position ?? 0) + 10_000_000)))
          }

          Spacer(minLength: 0)
          Button {
            options = false
            settings()
          } label: {
            Image(systemName: "gearshape").frame(width: 44, height: 44)
          }
          .accessibilityLabel("Settings").help("Settings")
        }
        Button("Done") { options = false }
          .tabStyle().frame(minWidth: 44, minHeight: 44)
          #if os(tvOS)
            .focused($focus, equals: .close)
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
        if !compact {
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
    }.frame(maxWidth: television ? 1220 : 660)
      .animation(motion ? .smooth(duration: 0.27) : nil, value: options)
  }
  #if os(tvOS)
    private var focusHint: String {
      switch focus {
      case .view:
        session.isApple
          ? "Shuffle" : reading ? "Return to " + mode.rawValue : "Switch to " + mode.next.rawValue
      case .lyrics: session.isApple ? "Repeat" : "Sing along  ·  Timing  ·  Wrong lyrics?"
      case .expand: "Hide controls  ·  Select to bring them back"
      case .more:
        session.isApple ? "Skip ten seconds  ·  Settings" : "Shuffle  ·  Repeat  ·  Settings"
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
      Text(verbatim: track.compactOutput).lineLimit(1).minimumScaleFactor(0.77)
    }
    .font(television ? .system(size: 27, weight: .medium) : .subheadline.weight(.medium))
    .foregroundStyle(seaGlass)
    .shadow(color: .black.opacity(0.48), radius: 4)
  }
}
