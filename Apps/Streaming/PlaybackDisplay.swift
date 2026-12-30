import SwiftUI

/// Restore the previous idle policy when the viewer releases the display.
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
          reason: "Aksara fullscreen art")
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

#if os(tvOS)
  enum TVAwakeTime: Int, CaseIterable {
    case system = 0
    case oneHour = 1
    case twoHours = 2
    case fourHours = 4
    case eightHours = 8
    case whileOpen = -1
    static let key = "tvAwakeHours"
    static let standard = Self.fourHours

    var title: String {
      switch self {
      case .system: "System default"
      case .oneHour: "1 hour"
      case .whileOpen: "While open"
      default: "\(rawValue) hours"
      }
    }

    var duration: Duration? {
      guard rawValue > 0 else { return nil }
      #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("--short-idle-test") { return .seconds(7) }
      #endif
      return .seconds(rawValue * 3600)
    }
  }

  /// The foreground scene owns this request across sheets, artwork changes,
  /// pauses and player handoffs. Only remote input extends a finite interval.
  @MainActor final class TVDisplaySession: NSObject, UIGestureRecognizerDelegate {
    private let display = PlaybackDisplay()
    private var policy = TVAwakeTime.system
    private var deadline: ContinuousClock.Instant?
    private var watch: Task<Void, Never>?
    private let input = UITapGestureRecognizer()

    func apply(_ setting: TVAwakeTime) {
      watch?.cancel()
      watch = nil
      input.view?.removeGestureRecognizer(input)
      policy = setting
      guard setting != .system else {
        display.update(false)
        return
      }
      if setting.duration != nil {
        input.delegate = self
        input.allowedPressTypes = [
          UIPress.PressType.select, .menu, .playPause, .upArrow, .downArrow, .leftArrow,
          .rightArrow,
        ].map { NSNumber(value: $0.rawValue) }
        input.cancelsTouchesInView = false
        input.delaysTouchesEnded = false
        attachToWindow()
      }
      renew()
    }

    private func attachToWindow() {
      guard input.view == nil, policy.duration != nil else { return }
      let window = UIApplication.shared.connectedScenes.compactMap {
        ($0 as? UIWindowScene)?.keyWindow
      }.first
      window?.addGestureRecognizer(input)
    }

    // Observe the start of input, then decline every gesture. Select, Back,
    // swipes and playback buttons still go to their normal tvOS targets.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent)
      -> Bool
    {
      if policy != .system && (event.type == .presses || event.type == .touches) { renew() }
      return false
    }

    private func renew() {
      deadline = policy.duration.map { .now + $0 }
      guard watch == nil else { return }
      display.update(true)
      watch = Task { [weak self] in
        while !Task.isCancelled {
          let check = ContinuousClock.now + .seconds(15)
          let next = min(self?.deadline ?? check, check)
          do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
          guard let self, !Task.isCancelled else { return }
          if let deadline = self.deadline, .now >= deadline {
            self.display.update(false)
            self.watch = nil
            return
          }
          if UIApplication.shared.applicationState == .active {
            self.attachToWindow()
            self.display.update(true)
          }
        }
      }
    }
  }
#else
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
#endif
