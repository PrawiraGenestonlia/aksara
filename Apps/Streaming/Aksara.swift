import AksaraKit
import AksaraServices
import SwiftUI

#if os(tvOS)
  let television = true
#else
  let television = false
#endif

@MainActor @Observable final class Navigation {
  enum Destination { case settings, find, back, shelf, player, lyrics }
  var destination: Destination?
}

@main struct Aksara: App {
  init() {
    let defaults = UserDefaults.standard
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if previewArguments.contains("--initial-gallery") {
        defaults.set("Gallery", forKey: "roomMode")
        defaults.set(false, forKey: "readAlong")
      }
    #endif
    if defaults.string(forKey: "roomMode") == "Karaoke" {
      defaults.set(true, forKey: "readAlong")
    }
    if RoomMode(rawValue: defaults.string(forKey: "roomMode") ?? "") == nil {
      defaults.set(RoomMode.world.rawValue, forKey: "roomMode")
    }
  }
  @State private var session = ListeningSession.application()
  @State private var navigation = Navigation()
  #if os(tvOS)
    @Environment(\.scenePhase) private var phase
    @AppStorage(TVAwakeTime.key) private var awakeTime = TVAwakeTime.standard
    @State private var tvDisplay = TVDisplaySession()
  #endif
  #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    private func route(_ destination: Navigation.Destination) {
      openWindow(id: "player")
      navigation.destination = destination
    }
  #endif
  var body: some Scene {
    #if os(macOS)
      Window("Aksara", id: "player") {
        #if DEBUG && AKSARA_APPLE_MUSIC
          if CommandLine.arguments.contains("--check-music-service") {
            Text("Checking MusicKit…").task { await AppleMusicClient.checkService() }
          } else {
            StreamHome(session: session, navigation: navigation).frame(
              minWidth: 780, minHeight: 540)
          }
        #else
          StreamHome(session: session, navigation: navigation).frame(minWidth: 780, minHeight: 540)
        #endif
      }.windowStyle(.hiddenTitleBar).defaultSize(width: 1240, height: 780)
        .commands {
          CommandGroup(replacing: .appSettings) {
            Button("Advanced Settings…") { route(.settings) }.keyboardShortcut(",", modifiers: .command)
          }
          CommandMenu("Listening") {
            Button(session.isApple ? "Show Lyrics" : "Open Live Gallery") {
              route(.lyrics)
            }.keyboardShortcut("l", modifiers: .command).disabled(session.spotify.busy || session.requesting)
            Button("Find in Library") { route(.find) }.keyboardShortcut("f", modifiers: .command)
              .disabled(!session.hasLibrary)
            Button("Back") { route(.back) }.keyboardShortcut("[", modifiers: .command)
            Button("Now Playing") { route(.player) }.keyboardShortcut("1", modifiers: .command)
              .disabled(!session.connected)
            Button(session.spotify.readingDesktop ? "Leave Live Gallery" : "Open Library") {
              route(.shelf)
            }.keyboardShortcut("2", modifiers: .command).disabled(!session.connected)
            Button("Mini Player") { openWindow(id: "mini") }.keyboardShortcut(
              "m", modifiers: [.command, .shift])
          }
        }
      Window("Mini Player", id: "mini") {
        CompactPlayer(session: session) { route(.lyrics) }
          .onOpenURL { session.spotify.receive($0) }
      }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).windowLevel(.floating)
        .defaultLaunchBehavior(.suppressed)
    #elseif os(tvOS)
      WindowGroup {
        StreamHome(session: session, navigation: navigation)
          #if DEBUG && targetEnvironment(simulator)
            .overlay {
              if CommandLine.arguments.contains("--idle-audit") {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                  Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                      UIApplication.shared.isIdleTimerDisabled ? "Idle disabled" : "Idle restored")
                    .accessibilityValue(awakeTime.title)
                }
              }
            }
          #endif
      }
      .onChange(of: phase == .active ? awakeTime : .system, initial: true) { _, policy in
        tvDisplay.apply(policy)
      }
    #else
      WindowGroup { StreamHome(session: session, navigation: navigation) }
    #endif
  }
}

struct StreamHome: View {
  let session: ListeningSession
  private var spotify: SpotifySession { session.spotify }
  let navigation: Navigation
  @State private var cueing: Release?
  @State private var options = false
  private func start(_ selection: Release, _ parent: Release?) {
    guard !session.sending, cueing == nil else { return }
    cueing = selection
    session.play(selection, parent: parent)
  }
  @State private var find = 0
  @State private var back = 0
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("still") private var still = false
  @State private var settings = false
  @State private var browsing = false
  @State private var showShelfWhileChecking = false
  @State private var following = false
  @State private var visit: UUID?
  @State private var galleryIndex = 0
  #if os(macOS)
    @State private var galleryControls = GalleryControls()
  #endif
  private var exhibition: Bool { visit != nil }
  // Preserve the stage across an empty playback sample during Spotify Connect handoff.
  @State private var immersive = false
  @AppStorage("keepControls") private var keepControls = false
  @State private var awaitingStart = true
  @State private var continuity = CurrentStage()
  private func openGallery() {
    #if os(macOS)
      showLyrics()
    #else
      spotify.connect(spotify.savedClient)
    #endif
  }

  /// Viewing an idle player must never start playback or choose a speaker.
  private func showLyrics() {
    #if os(macOS)
      if !session.connected && !session.requesting && !session.isApple {
        spotify.startReadingDesktop()
      }
    #endif
    guard session.connected else { return }
    if !session.lyricsEnabled { session.enableLyrics(true) }
    enterGallery()
  }

  private func enterGallery() {
    options = false
    settings = false
    find = 0
    browsing = false
    following = true
    awaitingStart = true
    revealPerformance()
  }

  private func returnToShelf() {
    following = false
    find = 0
    immersive = false
    #if os(macOS)
      galleryControls.autoHide(false)
      if spotify.readingDesktop {
        spotify.stopReadingDesktop()
        browsing = false
        return
      }
    #endif
    browsing = true
  }

  private var waitingMessage: String {
    if spotify.readingDesktop { return spotify.message }
    if session.message == "Private session" { return "Lyrics are paused for this private session." }
    if session.message == "Pick a record to play" || session.isApple {
      return "Play a song in " + session.source.rawValue + " and the lyrics will appear here."
    }
    return session.message
  }

  private var awaitingPlayback: some View {
    ZStack {
      Stage(score: .instrumental, time: 9_000_000, still: true,
        design: StageDesign(pair: ScenePair.all[54]), overrideMode: .world)
        .ignoresSafeArea().accessibilityHidden(true)
      Color.black.opacity(0.52).ignoresSafeArea()
      VStack(spacing: television ? 30 : 16) {
        Text("Now Playing").font(.system(size: television ? 84 : 46, design: .serif))
        Text(waitingMessage)
          .font(television ? .title3 : .body).foregroundStyle(ink.opacity(0.85))
          .frame(maxWidth: television ? 960 : 440)
        Button(spotify.readingDesktop ? "Done" : "Record shelf", action: returnToShelf)
          .tabStyle().frame(minHeight: 44)
      }.multilineTextAlignment(.center).padding(30)
    }
    #if os(tvOS)
      .onExitCommand(perform: returnToShelf)
    #endif
  }
  private var automaticStage: Bool {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if previewArguments.contains("--controls") || previewArguments.contains("--options") {
        return false
      }
    #endif
    return television && !keepControls && session.lyricsEnabled
  }
  private func revealPerformance() {
    guard awaitingStart, !browsing, cueing == nil, !settings, !session.changing,
      session.track?.playing == true
    else { return }
    awaitingStart = false
    if automaticStage { immersive = true }
  }

  private var projecting: Bool {
    #if os(tvOS)
      false
    #else
      session.lyricsEnabled && StageOutput.shared.presenting
    #endif
  }

  private func performance(_ track: PlayingTrack) -> some View {
    var view = NowPlaying(
      session: session, track: track, settings: { settings = true },
      library: returnToShelf, hidden: $immersive, options: $options, continuity: continuity)
    #if !os(tvOS)
      view.projectionOnly = browsing || cueing != nil || phase == .background
    #endif
    return view.id(track.song).transition(.identity)
  }

  #if os(macOS)
    private var playShortcut: (() -> Void)? {
      guard !browsing, !settings, cueing == nil, !options, session.canControl,
        !session.changing, !session.sending, let track = session.track
      else { return nil }
      let action: PlaybackCommand = track.playing ? .pause : .play
      guard track.allows(action) else { return nil }
      return { session.send(action, song: track.song) }
    }
  #endif

  private var player: some View {
    ZStack {
      paper.ignoresSafeArea()
      if !session.connected {
        GalleryEntrance(
          session: session, index: $galleryIndex, open: openGallery, enter: { visit = UUID() })
      } else if let track = session.sequence.snapshot, (!browsing && cueing == nil) || projecting {
        performance(track)
      } else if following && !browsing && cueing == nil {
        if !session.isApple {
          GalleryWaiting(
            index: galleryIndex, spotify: spotify, message: waitingMessage,
            leave: returnToShelf, settings: { settings = true }, options: $options)
        } else {
          awaitingPlayback
        }
      } else if !browsing && immersive && cueing == nil {
        waitingRoom
      } else if !browsing && session.checking && !showShelfWhileChecking && cueing == nil {
        Pressing(title: "", side: television ? 350 : 170).opacity(0.48)
          .accessibilityElement(children: .ignore).accessibilityLabel("Checking Spotify")
      }
      if session.connected
        && (browsing
          || (session.sequence.snapshot == nil && cueing == nil
            && !following && !immersive && (!session.checking || showShelfWhileChecking)))
      {
        CollectionView(
          session: session, settings: { settings = true }, exhibit: { visit = UUID() },
          lyrics: showLyrics, now: {
            browsing = false
            awaitingStart = true
            revealPerformance()
            find = 0
          },
          find: find, back: back, start: start
        ).id(session.source).disabled(cueing != nil).accessibilityHidden(cueing != nil)
      }
      if let cueing {
        CueRecord(item: cueing, still: still || reduce).transition(.opacity)
          .accessibilityLabel("Starting " + cueing.name)
      }
    }
    .animation(reduce || still ? nil : .easeOut(duration: 0.23), value: browsing)
    .animation(reduce || still ? nil : .easeInOut(duration: 0.26), value: cueing?.id)
    .onChange(of: browsing) {
      if browsing { following = false }
      options = false
      revealPerformance()
    }
    .onChange(of: session.track?.playing, initial: true) { revealPerformance() }
    .onChange(of: cueing?.uri) { revealPerformance() }
    .onChange(of: settings) { revealPerformance() }
    .onChange(of: session.sequence.snapshot?.song) {
      options = false
      #if os(macOS)
        if session.sequence.snapshot == nil { galleryControls.autoHide(false) }
      #endif
      if following && session.sequence.snapshot == nil { immersive = false; awaitingStart = true }
      if continuity.snapshot?.song != session.sequence.snapshot?.song { continuity.snapshot = nil }
    }

    .onChange(of: spotify.choosingOutput) {
      if spotify.choosingOutput {
        cueing = nil
        browsing = true
      }
    }
    .onChange(of: session.feedback) { if session.feedback != nil { cueing = nil } }
    .onChange(of: session.track?.song) { if session.track != nil && !browsing { cueing = nil } }
    .task(id: cueing?.uri) {
      guard cueing != nil else { return }
      do {
        try await Task.sleep(for: .seconds(12))
        while session.sending || session.changing { try await Task.sleep(for: .milliseconds(400)) }
        cueing = nil
      } catch {}
    }
    .preferredColorScheme(.dark).foregroundStyle(ink).tint(ink)
    #if os(macOS)
      .environment(galleryControls)
      .background(windowKeys)
    #endif
  }

  #if os(macOS)
    private var windowKeys: some View {
      PlayerWindowKeys(
        gallery: galleryControls,
        escape: { window in
          if !options && !immersive && !browsing && window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
          } else if galleryControls.resting {
            galleryControls.reveal()
          } else {
            navigation.destination = .back
          }
        }, tab: { galleryControls.keyboard() }, togglePlayback: playShortcut)
        .onChange(of: browsing || !session.connected) { _, leftPlayer in
          if leftPlayer { galleryControls.restoreWindow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
          guard let host = note.object as? NSWindow, host === galleryControls.window else { return }
          if browsing || !session.connected { galleryControls.restoreWindow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
          guard let host = note.object as? NSWindow, host === galleryControls.window else { return }
          galleryControls.leftFullScreen()
          immersive = false
        }
    }
  #endif

  private var waitingRoom: some View {
    ZStack {
      paper.ignoresSafeArea()
      Pressing(title: "", side: television ? 350 : 170).opacity(0.35)
    }.contentShape(Rectangle())
      #if os(tvOS)
        .focusable().focusEffectDisabled()
        .onExitCommand { immersive = false }
      #endif
      .onTapGesture { immersive = false }
      .accessibilityElement(children: .ignore)
      .task {
        // A brief handoff can leave the stage empty. Return to the shelf if it ends.
        do { try await Task.sleep(for: .seconds(4)) } catch { return }
        if session.sequence.snapshot == nil && !Task.isCancelled {
          awaitingStart = true
          immersive = false
        }
      }
      .accessibilityLabel("Waiting for playback")
      .accessibilityHint("Show the record shelf")
  }

  private var navigationLayer: some View {
    player
      .onChange(of: navigation.destination, initial: true) { _, target in
        guard let target else { return }
        navigation.destination = nil
        switch target {
        case .lyrics: showLyrics()
        case .settings:
          options = false
          settings = true
        case .shelf:
          settings = false
          returnToShelf()
        case .find:
          following = false
          settings = false
          immersive = false
          browsing = true
          find += 1
        case .player:
          settings = false
          following = session.connected
          browsing = false
        case .back:
          if spotify.choosingOutput {
            spotify.closeOutputs()
          } else if options {
            options = false
          } else if settings {
            settings = false
          } else if immersive {
            immersive = false
          } else if following {
            returnToShelf()
          } else if browsing || session.track == nil {
            back += 1
          } else {
            browsing = true
          }
        }
      }
      .sheet(
        isPresented: Binding(
          get: { spotify.choosingOutput }, set: { if !$0 { spotify.closeOutputs() } })
      ) {
        OutputPicker(spotify: spotify) { entry, parent, id in
          cueing = entry
          spotify.play(entry, parent: parent, device: id)
        }
      }
      .sheet(isPresented: $settings) { Preferences(session: session) }
      .alert(
        session.source.rawValue,
        isPresented: Binding(
          get: { session.feedback != nil }, set: { if !$0 { session.feedback = nil } })
      ) {
        Button("OK") { session.feedback = nil }
      } message: {
        Text(session.feedback ?? "")
      }
  }

  var body: some View {
    ZStack {
      if let visit {
        Exhibition(startAt: galleryIndex) { self.visit = nil }.id(visit)
      } else {
        navigationLayer
      }
    }
    .onOpenURL { spotify.receive($0) }
    .animation(still || reduce ? nil : .easeInOut(duration: 0.42), value: exhibition)
    .onChange(of: navigation.destination) {
      if exhibition && navigation.destination != nil { visit = nil }
    }
    #if os(macOS)
      .onDisappear {
        // Closing this viewer also ends its optional Automation session.
        // Reopening a mini player must never start a new local read.
        galleryControls.autoHide(false)
        spotify.stopReadingDesktop()
        session.visible("player", false)
      }
    #endif
      #if !os(tvOS)
        .modifier(OutputLifecycle(playback: session))
      #endif
      .task { await LetterView.prepare() }
      #if !os(tvOS)
        .modifier(
          PerformanceDisplay(
            playing: exhibition || session.sequence.snapshot?.playing == true,
            immersive: exhibition || (immersive && !browsing && session.connected),
            showingPlayer: !browsing && session.sequence.snapshot != nil)
        )
      #endif
      .task(id: session.connected && session.checking) {
        // A slow status request must not block browsing.
        showShelfWhileChecking = false
        guard session.connected, session.checking else { return }
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        if session.checking && !immersive && !Task.isCancelled { showShelfWhileChecking = true }
      }
      .onChange(of: session.source) {
        following = false
        options = false
        settings = false
        cueing = nil
        browsing = false
        awaitingStart = true
        find = 0
        back = 0
        immersive = false
        continuity = CurrentStage()
        if session.isApple && phase == .active { session.setActive(true) }
      }
      .onChange(of: session.started) {
        find = 0
        awaitingStart = true
        browsing = false
        cueing = nil
        revealPerformance()
      }
      .onChange(of: keepControls) { if keepControls { immersive = false } }
      .onChange(of: session.lyricsEnabled) {
        if !session.lyricsEnabled {
          immersive = false
          continuity.snapshot = nil
        }
      }
      .onChange(of: session.connected) {
        cueing = nil
        if !session.connected {
          following = false
          continuity.snapshot = nil
          awaitingStart = true
          immersive = false
          browsing = false
          settings = false
        }
      }
      .onChange(of: session.hasLibrary) { if session.hasLibrary { settings = false } }
      #if os(macOS)
        // Only a new sign-in should open the library. Restoring a grant or
        // refreshing it in the background must never interrupt the artwork.
        .onChange(of: spotify.completedSignIn) {
          guard !session.isApple, session.hasLibrary else { return }
          settings = false
          returnToShelf()
        }
      #else
        .onChange(of: spotify.completedSignIn) {
          // A completed login should respect any existing lyric preference.
          if !session.isApple && session.connected { enterGallery() }
        }
      #endif
      .onChange(of: phase, initial: true) { _, current in
        #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
          if !session.isApple && previewArguments.contains("--welcome") { return }
          if !session.isApple
            && (previewArguments.contains("--proof")
              || previewArguments.contains("--preview-stream")
              || previewArguments.contains("--preview-library"))
          {
            guard !session.connected else { return }
            spotify.preview()
            browsing = previewArguments.contains("--preview-library")
            immersive = previewArguments.contains("--immersive")
            settings = previewArguments.contains("--settings")
            options = previewArguments.contains("--options")
            revealPerformance()
            return
          }
        #endif
        #if os(macOS)
          session.visible("player", current != .background)
        #else
          if current != .inactive {
            #if os(iOS)
              if current == .active || !StageOutput.shared.floating {
                session.setActive(current == .active)
              }
            #else
              session.setActive(current == .active)
            #endif
          }
        #endif
      }
  }
}

private struct ConnectStyle: ViewModifier {
  let secondary: Bool
  @ViewBuilder func body(content: Content) -> some View {
    if secondary { content.tabStyle() } else { content.primaryActionStyle() }
  }
}

struct Connection: View {
  let spotify: SpotifySession
  var leading = false
  var body: some View {
    VStack(alignment: leading ? .leading : .center, spacing: television ? 24 : 14) {
      if spotify.busy {
        ProgressView(spotify.message)
        if spotify.canCancel { Button("Cancel") { spotify.endLogin() } }
      } else {
        Button {
          spotify.connect(spotify.savedClient)
        } label: {
          Label(
            spotify.connected ? "Update Spotify access" : spotifySignInLabel,
            systemImage: "headphones"
          )
          #if os(tvOS)
            .font(.system(size: 33, weight: .semibold)).frame(minHeight: 52)
          #elseif os(iOS)
            .font(.headline).padding(.horizontal, leading ? 4 : 24).frame(minHeight: 46)
          #else
            .font(.headline).frame(minHeight: 44)
          #endif
        }.modifier(ConnectStyle(secondary: leading))
        if spotify.connected {
          Text("Playback, controls and your library in one sign-in.")
            .font(television ? .system(size: 25) : .subheadline).opacity(0.72)
            .multilineTextAlignment(leading ? .leading : .center).fixedSize(
              horizontal: false, vertical: true)
        }
        if let error = spotify.loginError
          ?? (!spotify.connected && !spotify.message.hasPrefix("Connect once")
            ? spotify.message : nil)
        {
          Text(error).font(.footnote).multilineTextAlignment(.center)
          #if os(iOS) || os(macOS)
            Button("Sign in through browser") {
              spotify.connect(spotify.savedClient, browser: true)
            }
          #endif
        }
      }
    }
  }

  private var spotifySignInLabel: String {
    #if os(macOS)
      "Sign in to Spotify"
    #else
      "Connect Spotify"
    #endif
  }
}

#if AKSARA_APPLE_MUSIC
  struct AppleConnection: View {
    let session: ListeningSession
    var inSettings = false
    var body: some View {
      VStack(spacing: 9) {
        let connect = Button {
          Task { await session.chooseAppleMusic() }
        } label: {
          Label(session.requesting ? "Connecting…" : "Use Apple Music", systemImage: "music.note")
            .font(television ? .system(size: 33, weight: .semibold) : .headline)
            .frame(minHeight: television ? 52 : 46)
            .padding(.horizontal, television ? 0 : 18)
        }
        .accessibilityIdentifier("choose-apple-music")
        .disabled(session.requesting || session.sending || session.spotify.busy)
        if inSettings { connect } else { connect.primaryActionStyle() }
        if let message = session.accessMessage {
          Text(message).font(.callout).multilineTextAlignment(.center).fixedSize(
            horizontal: false, vertical: true)
        }
      }
    }
  }

#endif

/// Native tvOS buttons can inherit the gallery's pale tint even when their
/// focused background turns white. Read focus inside the label, not the form.
private struct SettingsLabel<Content: View>: View {
  var destructive = false
  @ViewBuilder var content: Content
  #if os(tvOS)
    @Environment(\.isFocused) private var focused
  #endif

  var body: some View {
    #if os(tvOS)
      content.foregroundStyle(focused ? paper : destructive ? .red : ink)
    #else
      content
    #endif
  }
}

struct Preferences: View {
  @State private var info = false
  let session: ListeningSession
  private var spotify: SpotifySession { session.spotify }
  @Environment(\.dismiss) private var dismiss
  @AppStorage("still") private var still = false
  @AppStorage("larger") private var larger = false
  @AppStorage("automaticDirection") private var automatic = true
  @AppStorage("keepControls") private var keepControls = false
  #if os(tvOS)
    @AppStorage(TVAwakeTime.key) private var awakeTime = TVAwakeTime.standard
  #endif
  @State private var confirming = false
  var body: some View {
    NavigationStack {
      Form {
        #if AKSARA_APPLE_MUSIC
          Section {
            if session.isApple {
              Label("Apple Music", systemImage: "checkmark.circle.fill")
              Button {
                session.chooseSpotify()
                dismiss()
              } label: {
                Label(
                  spotify.connected ? "Use Spotify" : "Choose another source",
                  systemImage: "headphones")
              }.accessibilityIdentifier("choose-spotify").disabled(session.sending)
            } else {
              Label("Spotify", systemImage: "checkmark.circle.fill")
              AppleConnection(session: session, inSettings: true)
            }
          } header: {
            Text("Music source")
          } footer: {
            Text(
              "Apple Music uses this device’s player. Spotify can follow playback on another speaker."
            )
          }
        #endif
        Section {
          Toggle(
            "Show lyrics",
            isOn: Binding(get: { session.lyricsEnabled }, set: { session.enableLyrics($0) }))
          if session.lyricsEnabled {
            Toggle("Larger lyrics", isOn: $larger)
            Toggle("Match art to lyrics", isOn: $automatic)
          }
          #if os(tvOS)
            Toggle("Show controls when music starts", isOn: $keepControls)
          #endif
          Toggle("Reduce motion", isOn: $still)
        } footer: {
          Text(
            "When lyrics are on, Aksara sends the song title, artist, album and length to LRCLIB. Art is chosen on this device."
          )
        }
        #if os(tvOS)
          Section {
            Picker("Keep TV awake", selection: $awakeTime) {
              ForEach(TVAwakeTime.allCases, id: \.self) { option in
                Text(option.title).tag(option)
              }
            }
          } footer: {
            Text("Using the remote restarts the timer. When it ends, your Apple TV sleep settings take over.")
          }
        #endif
        #if os(macOS)
          if !session.isApple && (!spotify.connected || spotify.readingDesktop) {
            Section("Spotify") {
              GallerySignIn(spotify: spotify, leave: spotify.stopReadingDesktop)
            }
          }
        #endif
        if !session.isApple && spotify.connected && !spotify.readingDesktop {
          #if os(iOS)
            Section {
              NavigationLink {
                CarPreferences(spotify: spotify)
              } label: {
                Label("CarPlay", systemImage: "car.fill")
              }.accessibilityIdentifier("carplay-settings")
            }
          #endif
          Section("Spotify") {
            if !spotify.hasLibrary || !spotify.canControl { Connection(spotify: spotify) }
            if let track = spotify.track { OutputLabel(track: track) }
            NavigationLink {
              PlaybackDevices(spotify: spotify)
            } label: {
              SettingsLabel { Text("Start music on") }
            }
            Button(role: .destructive) { confirming = true } label: {
              SettingsLabel(destructive: true) { Text("Disconnect Spotify") }
            }
              .confirmationDialog(
                "Disconnect Spotify on this device?", isPresented: $confirming,
                titleVisibility: .visible
              ) {
                Button("Disconnect", role: .destructive) {
                  spotify.disconnect()
                  dismiss()
                }
                Button("Cancel", role: .cancel) {}
              }
          }
        }
        Section {
          Button { info = true } label: {
            SettingsLabel { Text("Privacy & credits") }
          }
        }
      }.formStyle(.grouped).navigationTitle("Advanced Settings")
        .sheet(isPresented: $info) { ArtInformation() }
        #if !os(tvOS)
          .toolbar { Button("Done") { dismiss() } }
        #endif
    }
    #if os(macOS)
      .frame(width: 510, height: 530)
    #elseif os(tvOS)
      .foregroundStyle(.primary).tint(nil)
      .frame(idealWidth: 850, idealHeight: 790)
      .presentationSizing(.fitted)
    #endif
    .preferredColorScheme(.dark)
  }
}

// Both entry points edit the same preference for starting a new selection.
// Opening this screen never moves playback away from the current speaker.
struct PlaybackDevices: View {
  let spotify: SpotifySession
  var standalone = false
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var refreshing = false

  var body: some View {
    Form {
      if let track = spotify.track {
        Section("Playing on") { OutputLabel(track: track, concise: true) }
      }
      Section {
        Button {
          spotify.choose("")
        } label: {
          SettingsLabel {
            Label("Automatic", systemImage: spotify.pinned.isEmpty ? "checkmark.circle.fill" : "circle")
          }
        }
        ForEach(spotify.devices) { device in
          Button {
            spotify.choose(device.id ?? "")
          } label: {
            SettingsLabel {
              Label(device.name, systemImage: device.id == spotify.pinned ? "checkmark.circle.fill" : "circle")
            }
          }
        }
        Button { Task { await discover() } } label: {
          SettingsLabel { Text(refreshing ? "Looking…" : "Refresh devices") }
        }.disabled(refreshing)
        if let error { Text(error).font(.footnote) }
      } header: {
        Text("Start music on")
      } footer: {
        Text("When music is already playing, lyrics follow it on any speaker.")
      }
    }.formStyle(.grouped).navigationTitle("Playback devices").task { await discover() }
      #if os(tvOS)
        .foregroundStyle(.primary).tint(nil)
      #else
        .toolbar {
          if standalone { Button("Done") { dismiss() } }
        }
      #endif
  }

  private func discover() async {
    guard !refreshing else { return }
    refreshing = true
    defer { refreshing = false }
    error = nil
    do {
      try await spotify.discover()
      if spotify.devices.isEmpty { error = "No available devices. Open Spotify on a player." }
    } catch {
      if !Task.isCancelled { self.error = "Couldn’t refresh device list." }
    }
  }
}
