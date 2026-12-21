import AksaraKit
import Foundation

func uptime() -> Micros { Micros(ProcessInfo.processInfo.systemUptime * 1_000_000) }

@main @MainActor struct Playback {
  static func verify(_ label: String, _ condition: () -> Bool) async throws {
    for _ in 0..<300 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    print("Timed out checking \(label)")
    exit(1)
  }

  static func main() async throws {
    #if !AKSARA_PLAYBACK_TEST
      #error("The playback check requires the muted player")
    #endif
    let player = Player()
    defer { player.close() }
    player.open(nil, remember: false)
    try await verify("queue load") { player.tracks.count == 3 && player.loaded?.score?.family == .tide }
    player.toggle()
    try await verify("play") { player.position > 0.3 }
    player.toggle()
    try await verify("pause") { player.timeline.last?.playing == false }
    for i in 0..<100 {
      let goal = Double((i * 19) % 39) + 0.25
      player.seek(goal)
      try await verify("seek \(i)") { abs(player.position - goal) < 0.001 }
    }
    print("Muted AVPlayer started and paused. 100 paused seeks matched within 1 ms of player time.")
    for i in 0..<20 { player.select((i+1)%3,play:false) }
    try await verify("skip generation") { player.index == 2 && player.loaded?.score?.family == .halo }
    player.select(0,play:false)
    try await verify("reload") { player.loaded?.score?.family == .tide }
    print("After 20 rapid skips, only the latest score remained active.")
    player.toggle()
    for i in 0..<3 {
      try await verify("playing track \(i)") { player.index == i && player.position > 0.05 }
      let family = player.loaded?.score?.family
      guard family == [Family.tide,.folds,.halo][i] else { exit(1) }
      player.seek(player.duration - 0.35)
    }
    try await verify("natural end") { !player.begun && !player.wantsPlay && player.timeline.last == nil }
    print("All three tracks advanced through their natural end after seeking near the end. Final display cleared.")
  }
}
