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
  #if os(iOS)
    @State private var spotify = SpotifySession.phone
  #else
    @State private var spotify = SpotifySession()
  #endif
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
        StreamHome(spotify: spotify, navigation: navigation).frame(minWidth: 780, minHeight: 540)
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
        CompactPlayer(spotify: spotify, menu: false)
      }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).windowLevel(.floating)
        .defaultLaunchBehavior(.suppressed)
      MenuBarExtra("Aksara", systemImage: "waveform") {
        CompactPlayer(spotify: spotify, menu: true)
      }.menuBarExtraStyle(.window)
    #else
      WindowGroup { StreamHome(spotify: spotify, navigation: navigation) }
    #endif
  }
}

struct StreamHome: View {
  let spotify: SpotifySession
  let navigation: Navigation
  @State private var cueing: Release?
  @State private var options = false
  private func start(_ selection: Release, _ parent: Release?) {
    guard !spotify.sending, cueing == nil else { return }
    cueing = selection
    spotify.play(selection, parent: parent)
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
    return television && !keepControls && spotify.lyricsEnabled
  }
  private func revealPerformance() {
    guard awaitingStart, !browsing, cueing == nil, !settings, !spotify.changing,
      spotify.track?.playing == true
    else { return }
    awaitingStart = false
    if automaticStage { immersive = true }
  }

  private var projecting: Bool {
    #if os(tvOS)
      false
    #else
      StageOutput.shared.presenting
    #endif
  }

  private func performance(_ track: PlayingTrack) -> some View {
    var view = NowPlaying(
      spotify: spotify, track: track, settings: { settings = true },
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

  private var player: some View {
    ZStack {
      paper.ignoresSafeArea()
      if !spotify.connected {
        Welcome(spotify: spotify)
      } else if let track = spotify.sequence.snapshot, (!browsing && cueing == nil) || projecting {
        performance(track)
      } else if !browsing && immersive && cueing == nil {
        waitingRoom
      } else if !browsing && spotify.checking && cueing == nil {
        Pressing(title: "", side: television ? 350 : 170).opacity(0.48)
          .accessibilityElement(children: .ignore).accessibilityLabel("Checking Spotify")
      }
      if spotify.connected
        && (browsing
          || (spotify.sequence.snapshot == nil && cueing == nil
            && !immersive && !spotify.checking))
      {
        CollectionView(
          spotify: spotify, settings: { settings = true },
          now: {
            browsing = false
            awaitingStart = true
            revealPerformance()
            find = 0
          },
          find: find, back: back, start: start
        ).disabled(cueing != nil).accessibilityHidden(cueing != nil)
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
    .onChange(of: spotify.track?.playing, initial: true) { revealPerformance() }
    .onChange(of: cueing?.uri) { revealPerformance() }
    .onChange(of: settings) { revealPerformance() }
    .onChange(of: spotify.sequence.snapshot?.song) {
      options = false
      if continuity.snapshot?.song != spotify.sequence.snapshot?.song { continuity.snapshot = nil }
    }

    .onChange(of: spotify.choosingOutput) {
      if spotify.choosingOutput {
        cueing = nil
        browsing = true
      }
    }
    .onChange(of: spotify.feedback) { if spotify.feedback != nil { cueing = nil } }
    .onChange(of: spotify.track?.song) { if spotify.track != nil && !browsing { cueing = nil } }
    .task(id: cueing?.uri) {
      guard cueing != nil else { return }
      do {
        try await Task.sleep(for: .seconds(12))
        while spotify.sending || spotify.changing { try await Task.sleep(for: .milliseconds(400)) }
        cueing = nil
      } catch {}
    }
    .preferredColorScheme(.dark).foregroundStyle(ink).tint(ink)
    #if os(macOS)
      .background(PlayerEscape { navigation.destination = .back })
      .onDisappear { spotify.visible("player", false) }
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
        if spotify.sequence.snapshot == nil && !Task.isCancelled {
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
          } else if browsing || spotify.track == nil {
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
      .sheet(isPresented: $settings) { Preferences(spotify: spotify) }
      .alert(
        "Spotify",
        isPresented: Binding(
          get: { spotify.feedback != nil }, set: { if !$0 { spotify.feedback = nil } })
      ) {
        Button("OK") { spotify.feedback = nil }
      } message: {
        Text(spotify.feedback ?? "")
      }
      .onOpenURL { spotify.receive($0) }
  }

  var body: some View {
    navigationLayer
      #if !os(tvOS)
        .modifier(OutputLifecycle(spotify: spotify))
      #endif
      .task { await LetterView.prepare() }
      .modifier(
        PerformanceDisplay(
          playing: spotify.sequence.snapshot?.playing == true,
          immersive: immersive && !browsing && spotify.connected,
          showingPlayer: !browsing && spotify.sequence.snapshot != nil)
      )
      .task(id: spotify.connected && spotify.checking) {
        // A slow status request must not block browsing.
        guard spotify.connected, spotify.checking else { return }
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        if spotify.checking && !immersive && !Task.isCancelled { browsing = true }
      }
      .onChange(of: spotify.started) {
        find = 0
        awaitingStart = true
        browsing = false
        if spotify.track != nil { cueing = nil }
        revealPerformance()
      }
      .onChange(of: keepControls) { if keepControls { immersive = false } }
      .onChange(of: spotify.lyricsEnabled) {
        if !spotify.lyricsEnabled {
          immersive = false
          continuity.snapshot = nil
        }
      }
      .onChange(of: spotify.connected) {
        cueing = nil
        if !spotify.connected {
          continuity.snapshot = nil
          awaitingStart = true
          immersive = false
          browsing = false
          settings = false
        }
      }
      .onChange(of: spotify.hasLibrary) { if spotify.hasLibrary { settings = false } }
      .onChange(of: phase, initial: true) { _, current in
        #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
          if previewArguments.contains("--welcome") { return }
          if previewArguments.contains("--proof")
            || previewArguments.contains("--preview-stream")
            || previewArguments.contains("--preview-library")
          {
            guard !spotify.connected else { return }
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
          spotify.visible("player", current != .background)
        #else
          if current != .inactive {
            #if os(iOS)
              if current == .active || !StageOutput.shared.floating {
                spotify.setActive(current == .active)
              }
            #else
              spotify.setActive(current == .active)
            #endif
          }
        #endif
      }
  }
}

struct Welcome: View {
  let spotify: SpotifySession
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
        let invitation = VStack(spacing: 0) {
          if !wide { Spacer().frame(height: box.size.height * 0.11) }
          AksaraMark().frame(width: mark, height: mark)
          if wide { Spacer().frame(height: small ? 18 : mark * 0.32) } else { Spacer() }
          Text("See the lyrics to what’s playing on Spotify.")
            .font(television ? .system(size: 28, weight: .medium) : .headline)
            .foregroundStyle(ink.opacity(0.84)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).padding(.bottom, television ? 34 : 18)
          Connection(spotify: spotify)
            .frame(maxWidth: wide ? max(286, box.size.width * 0.44) : .infinity)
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

struct Preferences: View {
  let spotify: SpotifySession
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
        Section {
          Toggle(
            "Show lyrics",
            isOn: Binding(get: { spotify.lyricsEnabled }, set: { spotify.enableLyrics($0) }))
          if spotify.lyricsEnabled {
            Toggle("Larger lyrics", isOn: $larger)
            Toggle("Match art to lyrics", isOn: $automatic)
          }
          #if os(tvOS)
            Toggle("Show controls when music starts", isOn: $keepControls)
          #endif
          Toggle("Reduce motion", isOn: $still)
        } footer: {
          Text(
            "To find lyrics, Aksara shares the song title, artist, album and length with LRCLIB. Art is chosen on this device."
          )
        }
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
                      systemImage: device.id == spotify.pinned ? "checkmark.circle.fill" : "circle")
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
        #if os(tvOS)
          Button("Done") { dismiss() }
        #endif
      }.formStyle(.grouped).navigationTitle("Aksara")
        #if !os(tvOS)
          .toolbar { Button("Done") { dismiss() } }
        #endif
    }
    #if os(macOS)
      .frame(width: 490, height: 475)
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
