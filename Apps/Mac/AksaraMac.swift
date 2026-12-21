import AksaraKit
import SwiftUI

@main struct AksaraMac: App {
  @State private var player = Player()
  init() { loadFaces() }
  var body: some Scene {
    Window("Aksara", id: "main") {
      Console(player: player)
        .task {
          #if DEBUG
            if CommandLine.arguments.contains("--verify-studies") {
              await player.verify()
              return
            }
          #endif
          player.restore()
        }
        .onDisappear { player.close() }
    }
    .windowStyle(.hiddenTitleBar).defaultSize(width: 1100, height: 690)
    .commands {
      CommandMenu("Playback") {
        Button(player.wantsPlay ? "Pause" : "Play") { player.toggle() }.keyboardShortcut(
          .space, modifiers: [])
        Button("Forward 5 seconds") { player.seek(player.position + 5) }.keyboardShortcut(
          .rightArrow, modifiers: [])
        Button("Back 5 seconds") { player.seek(player.position - 5) }.keyboardShortcut(
          .leftArrow, modifiers: [])
        Button("Next track") { player.select(player.index + 1, play: true) }.keyboardShortcut(
          .rightArrow, modifiers: .shift)
        Button("Previous track") { player.select(max(0, player.index - 1), play: true) }
          .keyboardShortcut(.leftArrow, modifiers: .shift)
        Button("Full Screen") { NSApp.keyWindow?.toggleFullScreen(nil) }.keyboardShortcut(
          "f", modifiers: [])
      }
    }
    Window("Aksara Display", id: "display") { Performance(player: player) }
      .windowStyle(.hiddenTitleBar)
  }
}

struct Performance: View {
  let player: Player
  @AppStorage("still") var still = false
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    let moving = player.timeline.last?.playing == true
    TimelineView(
      .animation(
        minimumInterval: moving
          ? (still || reduce || ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 / 30.0 : 1 / 60.0)
          : 0.5, paused: !player.begun)
    ) { _ in
      let now = uptime()
      let idle = moving ? 0 : now - player.pausedAt
      let time = player.timeline.sample(host: now, residual: Micros(player.delay * 1000))
      Stage(
        score: idle < 180_000_000 && time != nil ? player.loaded?.score : nil, time: time ?? 0,
        opening: !player.begun, still: still
      )
      .opacity(idle > 90_000_000 && player.begun ? 0.35 : 1)
    }
    .background(paper).ignoresSafeArea()
  }
}

struct Console: View {
  @Bindable var player: Player
  @Environment(\.openWindow) var open
  @AppStorage("still") var still = false
  @State private var tv = Output(.tv)
  @State private var phone = Output(.phone)
  @State private var settings = false
  @State private var picker = false
  @State private var visible = true
  @State private var lastActivity = uptime()
  @State private var scrub: Double?
  var body: some View {
    ZStack(alignment: .bottom) {
      Performance(player: player)
        .contentShape(Rectangle()).onTapGesture { wake() }
      if visible || !player.wantsPlay || settings || picker || scrub != nil {
        transport.transition(.opacity)
          .padding(.horizontal, 32).padding(.bottom, 34)
      }
    }
    .frame(minWidth: 660, minHeight: 425)
    .preferredColorScheme(.dark)
    .onContinuousHover { phase in if case .active = phase { wake() } }
    .onChange(of: player.wantsPlay) {
      if player.wantsPlay && !visible { return }
      wake()
    }
    .task(id: lastActivity) {
      try? await Task.sleep(for: .milliseconds(2700))
      if !Task.isCancelled { withAnimation(.easeOut(duration: 0.32)) { visible = false } }
    }
    .fileImporter(isPresented: $picker, allowedContentTypes: [.folder]) { result in
      if case .success(let url) = result { player.open(url) }
    }
    .onAppear {
      tv.player = player
      phone.player = player
      player.broadcast = { [tv, phone] a, s in
        tv.publish(a, s)
        phone.publish(a, s)
      }
    }
    .task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        if (tv.enabled || phone.enabled) && player.timeline.last?.playing != true {
          player.sample(immediate: true)
        }
      }
    }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
    ) { _ in
      tv.suspend()
      phone.suspend()
    }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
    ) { _ in
      player.wakeFromSleep()
      tv.resume()
      phone.resume()
    }
    .onDisappear {
      tv.stop()
      phone.stop()
      player.broadcast = nil
    }
    .onExitCommand {
      if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
        window.toggleFullScreen(nil)
      }
    }
  }
  func wake() {
    visible = true
    lastActivity = uptime()
  }
  func stamp(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
  var transport: some View {
    VStack(spacing: 14) {
      ZStack {
        HStack(spacing: 16) {
          Menu {
            ForEach(player.tracks.indices, id: \.self) { i in
              Button(player.tracks[i].title) { player.select(i, play: true) }
            }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "music.note.list").font(.system(size: 17))
              VStack(alignment: .leading, spacing: 4) {
                Text(player.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(
                  player.tracks.isEmpty
                    ? player.message
                    : "\(player.demo ? "Studio studies" : "Local queue")   ·   \(player.index+1) of \(player.tracks.count)"
                )
                .font(.system(size: 12)).foregroundStyle(ink.opacity(0.62))
              }
            }.frame(maxWidth: 195, alignment: .leading)
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(
            horizontal: false, vertical: true
          ).frame(width: 190)
          Spacer()
          Button {
            picker = true
          } label: {
            Image(systemName: "folder")
          }.help("Open music folder").accessibilityLabel("Open music folder")
          Button {
            settings.toggle()
          } label: {
            Image(systemName: "slider.horizontal.3")
          }.help("Room and display").accessibilityLabel("Room and display")
            .popover(isPresented: $settings) { options }
          Button {
            NSApp.keyWindow?.toggleFullScreen(nil)
          } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
          }.help("Full screen (F)").accessibilityLabel("Full screen")
        }
        HStack(spacing: 24) {
          Button {
            player.select(max(0, player.index - 1), play: true)
          } label: {
            Image(systemName: "backward.fill")
          }.accessibilityLabel("Previous track")
          Button {
            player.toggle()
          } label: {
            Image(systemName: player.wantsPlay ? "pause.fill" : "play.fill").font(.system(size: 18))
              .foregroundStyle(paper).frame(width: 46, height: 46).background(ink, in: Circle())
          }.accessibilityLabel(player.wantsPlay ? "Pause" : "Play")
          Button {
            player.select(player.index + 1, play: true)
          } label: {
            Image(systemName: "forward.fill")
          }.accessibilityLabel("Next track")
        }.disabled(player.tracks.isEmpty)
      }
      HStack(spacing: 14) {
        Text(stamp(scrub ?? player.position))
        GeometryReader { g in
          let fraction = (scrub ?? player.position) / max(0.01, player.duration)
          ZStack(alignment: .leading) {
            Capsule().fill(ink.opacity(0.22)).frame(height: 2)
            Capsule().fill(ink).frame(width: g.size.width * fraction, height: 2)
            Circle().fill(ink).frame(width: 7, height: 7).offset(x: g.size.width * fraction - 3.5)
          }.frame(height: 16).contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0).onChanged { v in
                scrub = min(1, max(0, v.location.x / max(1, g.size.width))) * player.duration
              }.onEnded { _ in
                if let scrub { player.seek(scrub) }
                scrub = nil
              })
        }.frame(height: 16)
          .accessibilityElement().accessibilityLabel("Playback position")
          .accessibilityAdjustableAction {
            player.seek(player.position + ($0 == .increment ? 5 : -5))
          }
        Text(stamp(player.duration))
      }.font(.system(size: 11, design: .monospaced)).foregroundStyle(ink.opacity(0.72))
    }
    .buttonStyle(.plain).font(.system(size: 17)).foregroundStyle(ink)
    .padding(.horizontal, 26).padding(.top, 19).padding(.bottom, 14)
    .frame(maxWidth: 720)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
    .overlay(RoundedRectangle(cornerRadius: 26).stroke(ink.opacity(0.11)))
  }
  var options: some View {
    Form {
      Section("Playback") {
        Text(player.message)
        if let score = player.loaded?.score {
          Text("\(score.family.rawValue) · Line timing · \(score.cues.count) cues")
        }
        Button("Load studio studies") { player.open(nil) }
        Button("Open second display") { open(id: "display") }
        Toggle("Reduce motion", isOn: $still)
      }
      Section("Mac output \(player.route) · manual calibration") {
        Text("Picture delay  \(Int(player.delay)) ms")
        Slider(value: $player.delay, in: -1000...4000, step: 10)
        Button("Reset timing") { player.delay = 0 }
      }
      Section("Local network") {
        Text("Connect to share timed text and playback position with a trusted device nearby.")
        if !player.demo { Toggle("I can share this folder’s lyrics", isOn: $player.allowRelay) }
      }
      RoomPanel(output: tv)
      RoomPanel(output: phone)
    }.formStyle(.grouped).frame(width: 380, height: 500)
  }
}
