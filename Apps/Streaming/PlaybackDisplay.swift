import SwiftUI

/// One lease per visible performance. No changes to system sleep or screen saver preferences.
@MainActor final class PlaybackDisplay {
  #if os(macOS)
    private var lease: NSObjectProtocol?
  #else
    private var previous: Bool?
  #endif

  func update(_ active: Bool) {
    #if os(macOS)
      if active && lease == nil {
        lease = ProcessInfo.processInfo.beginActivity(
          options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
          reason: "Aksara fullscreen lyrics")
      } else if !active, let lease {
        ProcessInfo.processInfo.endActivity(lease)
        self.lease = nil
      }
    #else
      if active {
        if previous == nil { previous = UIApplication.shared.isIdleTimerDisabled }
        if !UIApplication.shared.isIdleTimerDisabled {
          UIApplication.shared.isIdleTimerDisabled = true
        }
        assert(UIApplication.shared.isIdleTimerDisabled)
      } else if let previous {
        UIApplication.shared.isIdleTimerDisabled = previous
        assert(UIApplication.shared.isIdleTimerDisabled == previous)
        self.previous = nil
      }
    #endif
  }
}

extension EnvironmentValues {
  @Entry var playerWindowFullscreen = false
}

struct PerformanceDisplay: ViewModifier {
  let playing: Bool
  let immersive: Bool
  let showingPlayer: Bool
  @Environment(\.scenePhase) private var phase
  @State private var display = PlaybackDisplay()
  @State private var fullscreenWindow = false
  @State private var visible = true

  private var awake: Bool {
    #if os(macOS)
      visible && phase != .background && playing
        && (immersive || (fullscreenWindow && showingPlayer))
    #elseif os(tvOS)
      // Remote playback is a visual performance on this device. Neither
      // Spotify pauses nor temporary absence of a track should end it.
      phase == .active && immersive
    #else
      phase == .active && playing && (immersive || StageOutput.shared.external)
    #endif
  }
  func body(content: Content) -> some View {
    content
      .environment(\.playerWindowFullscreen, fullscreenWindow)
      #if os(macOS)
        .onAppear { if let window = NSApp.keyWindow { sync(window) } }
        .onReceive(
          NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)
        ) { event in
          if let window = event.object as? NSWindow { sync(window) }
        }
        .onReceive(
          NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)
        ) { event in
          if let window = event.object as? NSWindow { sync(window) }
        }
        .onReceive(
          NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)
        ) { event in
          if let window = event.object as? NSWindow { sync(window) }
        }
      #endif
      .onAppear { display.update(awake) }
      .onChange(of: awake) { _, active in display.update(active) }
      #if os(tvOS)
        .task(id: awake) {
          guard awake else { return }
          while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            if !Task.isCancelled, UIApplication.shared.applicationState == .active {
              display.update(true)
            }
          }
        }
        #if DEBUG && targetEnvironment(simulator)
          .overlay {
            if CommandLine.arguments.contains("--idle-audit") {
              TimelineView(.periodic(from: .now, by: 1)) { _ in
                Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                .accessibilityLabel(
                  UIApplication.shared.isIdleTimerDisabled ? "Idle disabled" : "Idle restored")
              }
            }
          }
        #endif
      #endif
      .onDisappear { display.update(false) }
  }
  #if os(macOS)
    private func sync(_ window: NSWindow) {
      guard window.title == "Aksara" || window == NSApp.mainWindow else { return }
      fullscreenWindow = window.styleMask.contains(.fullScreen)
      visible = window.occlusionState.contains(.visible)
    }
  #endif
}
