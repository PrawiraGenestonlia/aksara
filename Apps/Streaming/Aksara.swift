import AksaraKit
import SwiftUI

#if os(tvOS)
  let television = true
#else
  let television = false
#endif

@MainActor @Observable final class Navigation {
  enum Destination { case settings, find, back, shelf, player }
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
      defaults.set(RoomMode.gallery.rawValue, forKey: "roomMode")
    }
  }
  @State private var session = ListeningSession.application()
  @State private var navigation = Navigation()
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
            Button("Settings…") { route(.settings) }.keyboardShortcut(",", modifiers: .command)
          }
          CommandMenu("Listening") {
            Button("Find in Library") { route(.find) }.keyboardShortcut("f", modifiers: .command)
            Button("Back") { route(.back) }.keyboardShortcut("[", modifiers: .command)
            Button("Now Playing") { route(.player) }.keyboardShortcut("1", modifiers: .command)
            Button("Record Shelf") { route(.shelf) }.keyboardShortcut("2", modifiers: .command)
            Button("Mini Player") { openWindow(id: "mini") }.keyboardShortcut(
              "m", modifiers: [.command, .shift])
          }
        }
      Window("Mini Player", id: "mini") {
        CompactPlayer(session: session, menu: false)
      }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).windowLevel(.floating)
        .defaultLaunchBehavior(.suppressed)
      MenuBarExtra("Aksara", systemImage: "waveform") {
        CompactPlayer(session: session, menu: true)
      }.menuBarExtraStyle(.window)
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
  // Preserve the stage across an empty playback sample during Spotify Connect handoff.
  @State private var immersive = false
  @AppStorage("keepControls") private var keepControls = false
  @State private var awaitingStart = true
  @State private var continuity = CurrentStage()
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
      library: {
        find = 0
        immersive = false
        browsing = true
      }, hidden: $immersive, options: $options, continuity: continuity)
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
        Welcome(session: session)
      } else if let track = session.sequence.snapshot, (!browsing && cueing == nil) || projecting {
        performance(track)
      } else if !browsing && immersive && cueing == nil {
        waitingRoom
      } else if !browsing && session.checking && cueing == nil {
        Pressing(title: "", side: television ? 350 : 170).opacity(0.48)
          .accessibilityElement(children: .ignore).accessibilityLabel("Checking Spotify")
      }
      if session.connected
        && (browsing
          || (session.sequence.snapshot == nil && cueing == nil
            && !immersive && !session.checking))
      {
        CollectionView(
          session: session, settings: { settings = true },
          now: {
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
      options = false
      revealPerformance()
    }
    .onChange(of: session.track?.playing, initial: true) { revealPerformance() }
    .onChange(of: cueing?.uri) { revealPerformance() }
    .onChange(of: settings) { revealPerformance() }
    .onChange(of: session.sequence.snapshot?.song) {
      options = false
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
      .background(
        PlayerWindowKeys(escape: { navigation.destination = .back }, togglePlayback: playShortcut)
      )
      .onDisappear { session.visible("player", false) }
    #endif
  }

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
        // A brief handoff can leave the stage empty. An ended session must
        // give the shelf and the system idle timer back to the listener.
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
        case .settings:
          options = false
          settings = true
        case .shelf:
          settings = false
          find = 0
          immersive = false
          browsing = true
        case .find:
          settings = false
          immersive = false
          browsing = true
          find += 1
        case .player:
          settings = false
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
      .onOpenURL { spotify.receive($0) }
  }

  var body: some View {
    navigationLayer
      #if !os(tvOS)
        .modifier(OutputLifecycle(playback: session))
      #endif
      .task { await LetterView.prepare() }
      .modifier(
        PerformanceDisplay(
          playing: session.sequence.snapshot?.playing == true,
          immersive: immersive && !browsing && session.connected,
          showingPlayer: !browsing && session.sequence.snapshot != nil)
      )
      .task(id: session.connected && session.checking) {
        // A slow status request must not block browsing.
        guard session.connected, session.checking else { return }
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        if session.checking && !immersive && !Task.isCancelled { browsing = true }
      }
      .onChange(of: session.source) {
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
          continuity.snapshot = nil
          awaitingStart = true
          immersive = false
          browsing = false
          settings = false
        }
      }
      .onChange(of: session.hasLibrary) { if session.hasLibrary { settings = false } }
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

struct Welcome: View {
  let session: ListeningSession
  private var spotify: SpotifySession { session.spotify }
  @State private var demo = false
  var body: some View {
    GeometryReader { box in
      let wide = box.size.width > box.size.height
      let small = box.size.height < 450
      let mark = min(television ? 215 : 130, min(box.size.width, box.size.height) * 0.29)
      ZStack {
        Veil().ignoresSafeArea()
        LinearGradient(
          colors: [paper.opacity(wide ? 0.28 : 0.1), .clear, paper.opacity(0.5)],
          startPoint: wide ? .leading : .top, endPoint: wide ? .trailing : .bottom
        ).ignoresSafeArea()
        #if os(iOS)
          // In landscape the two providers and the preview need the full height.
          // Keep the mark in the opposite half, away from the button stack.
          if small && wide {
            LinearGradient(
              colors: [paper.opacity(0.78), .clear], startPoint: .leading, endPoint: .trailing
            )
            .ignoresSafeArea()
            AksaraMark().frame(width: mark, height: mark)
              .position(x: box.size.width * 0.78, y: box.size.height * 0.5)
              .allowsHitTesting(false)
          } else if !wide {
            LinearGradient(
              colors: [.clear, paper.opacity(0.66), paper.opacity(0.28)],
              startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom
            ).ignoresSafeArea()
          }
        #endif
        let invitation = VStack(spacing: 0) {
          if !wide { Spacer().frame(height: box.size.height * 0.11) }
          if !small || !wide {
            AksaraMark().frame(width: mark, height: mark)
            if wide { Spacer().frame(height: mark * 0.32) } else { Spacer() }
          }
          #if AKSARA_APPLE_MUSIC
            let invitationTitle = "Choose how to listen"
          #else
            let invitationTitle = "Listen with Spotify"
          #endif
          Text(invitationTitle)
            .font(television ? .system(size: 28, weight: .medium) : .headline)
            .foregroundStyle(ink.opacity(0.84)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).padding(.bottom, television ? 34 : 18)
          VStack(spacing: television ? 24 : 12) {
            Connection(spotify: spotify).disabled(session.requesting)
            #if AKSARA_APPLE_MUSIC
              if !spotify.busy {
                AppleConnection(session: session)
                Text("Synced lyrics use song details to find a match on LRCLIB.")
                  .font(.callout).foregroundStyle(ink.opacity(0.8))
                  .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
              }
            #endif
          }.frame(maxWidth: wide ? max(286, box.size.width * 0.44) : .infinity)
          if !spotify.busy {
            Button {
              demo = true
            } label: {
              Label("Preview the lyrics", systemImage: "play.circle")
                .frame(minHeight: 44)
            }.tabStyle().padding(.top, television ? 18 : 6)
          }
        }.padding(.horizontal, wide ? box.size.width * 0.085 : 28)
          .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
        ViewThatFits(in: .vertical) {
          invitation
          ScrollView { invitation.padding(.vertical, 16) }
        }
      }
    }.theater($demo) { FirstListen() }
  }
}

private struct FirstListen: View {
  @Environment(\.dismiss) private var dismiss
  @AppStorage("still") private var still = false
  @State private var started: Micros?
  @State private var signal = 0
  @State private var visible = true
  private static let sample = try? Importer.read(
    """
    [00:00]A ripple on the water
    [00:03]the moon comes loose
    [00:06]Carry the light
    [00:09]across the bay
    [00:12]Carry the light
    [00:15]across the bay
    """, duration: 18_000_000)
  var body: some View {
    ZStack(alignment: .bottom) {
      TimelineView(.animation(minimumInterval: 1 / 30.0)) { _ in
        let t = started.map { max(0, uptime() - $0) } ?? 0
        Stage(
          score: Self.sample, time: t, still: still, design: StageDesign(pair: ScenePair.all[1]),
          controls: true, overrideMode: t < 9_000_000 ? .gallery : .world)
      }.ignoresSafeArea()
      Button("Done") { dismiss() }.tabStyle()
        .padding(.horizontal, 18).frame(minHeight: 44)
        .background(.ultraThinMaterial, in: Capsule())
        .opacity(visible ? 1 : 0.001)
        .padding(.bottom, television ? 40 : 24)
        #if os(tvOS)
          .onMoveCommand { _ in
            visible = true
            signal += 1
          }
        #endif
    }
    #if os(macOS)
      .frame(width: 760, height: 500)
    #elseif os(tvOS)
      .onExitCommand { dismiss() }
    #endif
    .task(id: signal) {
      #if os(tvOS)
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        withAnimation(still ? nil : .easeOut(duration: 0.32)) { visible = false }
      #endif
    }
    .task {
      await LetterView.prepare()
      started = uptime()
      do {
        try await Task.sleep(for: .seconds(18))
        dismiss()
      } catch {}
    }
  }
}

extension View {
  @ViewBuilder func primaryActionStyle() -> some View {
    #if os(tvOS)
      buttonStyle(RemoteStyle(kind: .primary)).focusEffectDisabled()
    #elseif os(macOS)
      // Keep a solid fill even when AppKit de-emphasizes an inactive window.
      buttonStyle(SolidAction())
    #else
      buttonStyle(.borderedProminent).tint(ink).foregroundStyle(paper).buttonBorderShape(.capsule)
    #endif
  }
}

#if os(macOS)
  private struct SolidAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label.font(.headline)
        .padding(.horizontal, 22).frame(minHeight: 46)
        .foregroundStyle(paper).background(ink, in: Capsule())
        .contentShape(Capsule()).opacity(configuration.isPressed ? 0.78 : 1)
    }
  }
#endif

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
            spotify.connected ? "Update Spotify access" : "Connect Spotify",
            systemImage: "headphones"
          )
          #if os(tvOS)
            .font(.system(size: 33, weight: .semibold)).frame(minHeight: 52)
          #elseif os(iOS)
            .font(.headline).padding(.horizontal, 24).frame(minHeight: 46)
          #endif
        }.primaryActionStyle()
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

struct Preferences: View {
  let session: ListeningSession
  private var spotify: SpotifySession { session.spotify }
  @Environment(\.dismiss) private var dismiss
  @AppStorage("still") private var still = false
  @AppStorage("larger") private var larger = false
  @AppStorage("automaticDirection") private var automatic = true
  @AppStorage("keepControls") private var keepControls = false
  @State private var error: String?
  @State private var refreshing = false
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
        if !session.isApple {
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
              Form {
                Section {
                  Button {
                    spotify.choose("")
                  } label: {
                    Label(
                      "Automatic",
                      systemImage: spotify.pinned.isEmpty ? "checkmark.circle.fill" : "circle")
                  }
                  ForEach(spotify.devices) { device in
                    Button {
                      spotify.choose(device.id ?? "")
                    } label: {
                      Label(
                        device.name,
                        systemImage: device.id == spotify.pinned
                          ? "checkmark.circle.fill" : "circle")
                    }
                  }
                  Button(refreshing ? "Looking…" : "Refresh devices") { Task { await discover() } }
                    .disabled(refreshing)
                  if let error { Text(error).font(.footnote) }
                } footer: {
                  Text("When music is already playing, lyrics follow it on any speaker.")
                }
              }.formStyle(.grouped).navigationTitle("Start music on").task { await discover() }
                #if os(macOS)
                  .toolbar { Button("Done") { dismiss() } }
                #endif
            } label: {
              Text("Start music on")
            }
            Button("Disconnect Spotify", role: .destructive) { confirming = true }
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
        #if os(tvOS)
          Button("Done") { dismiss() }
        #endif
      }.formStyle(.grouped).navigationTitle("Aksara")
        #if !os(tvOS)
          .toolbar { Button("Done") { dismiss() } }
        #endif
    }
    #if os(macOS)
      .frame(width: 510, height: 530)
    #endif
    .preferredColorScheme(.dark)
  }
  private func discover() async {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if spotify.proof { return }
    #endif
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
