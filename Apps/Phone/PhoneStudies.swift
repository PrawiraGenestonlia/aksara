import AVFoundation
import AksaraKit
import SwiftUI

/// Created only by an explicit tap on Play. The Spotify and Mac modes never create a player.
@MainActor @Observable final class PhoneStudies {
  struct Song {
    let name: String
    let audio: URL
    let score: Score
  }
  private var songs: [Song] = []
  private var player: AVQueuePlayer?
  private var items: [AVPlayerItem] = []
  private var observer: Any?
  private var base = 0
  private(set) var index = 0
  private(set) var playing = false
  private(set) var active = false
  private(set) var seconds: Double = 0
  private(set) var message = ""
  var song: Song? { songs.indices.contains(index) ? songs[index] : nil }
  var duration: Double { Double(song?.score.duration ?? 0) / 1e6 }

  func start(at index: Int = 0, muted: Bool = false) {
    if !muted && AVAudioSession.sharedInstance().isOtherAudioPlaying {
      message = "Pause other audio before playing these studies."
      return
    }
    do {
      let names = ["01 - After Rain", "02 - Paper Birds", "03 - Senja"]
      songs = try names.enumerated().map { i, name in
        guard
          let url = Bundle.main.url(
            forResource: name, withExtension: "wav", subdirectory: "Samples"),
          let text = Bundle.main.url(
            forResource: name, withExtension: "lrc", subdirectory: "Samples")
        else { throw FormatError.invalid }
        let score = try Importer.read(
          String(contentsOf: text, encoding: .utf8),
          duration: [40_000_000, 24_000_000, 26_000_000][i])
        return Song(name: String(name.dropFirst(5)), audio: url, score: score)
      }
      message = ""
      select(index, muted: muted)
    } catch { message = "The studies couldn’t be opened." }
  }
  func select(_ n: Int, muted: Bool = false) {
    let quiet = player?.isMuted ?? muted
    stop()
    guard songs.indices.contains(n) else { return }
    base = n
    index = n
    items = songs[n...].map { AVPlayerItem(url: $0.audio) }
    let queue = AVQueuePlayer(items: items)
    queue.isMuted = quiet
    player = queue
    active = true
    observer = queue.addPeriodicTimeObserver(
      forInterval: CMTime(value: 1, timescale: 10), queue: .main
    ) { [weak self, weak queue] _ in
      MainActor.assumeIsolated {
        guard let self, let queue, self.player === queue else { return }
        self.update(queue)
      }
    }
    queue.play()
  }
  private func update(_ queue: AVQueuePlayer) {
    guard let item = queue.currentItem, let i = items.firstIndex(where: { $0 === item }) else {
      stop()
      return
    }
    if item.status == .failed {
      stop()
      message = "Audio unavailable."
      return
    }
    index = base + i
    playing = queue.timeControlStatus == .playing
    let t = queue.currentTime().seconds
    seconds = t.isFinite ? min(duration, max(0, t)) : 0
  }
  func frame() -> (Score?, Micros) {
    guard let player, let item = player.currentItem,
      let i = items.firstIndex(where: { $0 === item })
    else { return (nil, 0) }
    let t = player.currentTime()
    guard t.isNumeric else { return (nil, 0) }
    return (songs[base + i].score, t.convertScale(1_000_000, method: .roundHalfAwayFromZero).value)
  }
  func toggle() {
    guard let player else { return }
    if player.timeControlStatus == .paused { player.play() } else { player.pause() }
    update(player)
  }
  func seek(_ seconds: Double) {
    player?.seek(
      to: CMTime(seconds: min(duration, max(0, seconds)), preferredTimescale: 1_000_000),
      toleranceBefore: .zero, toleranceAfter: .zero)
  }
  func stop() {
    if let observer {
      player?.removeTimeObserver(observer)
      self.observer = nil
    }
    player?.pause()
    player?.removeAllItems()
    player = nil
    items = []
    seconds = 0
    playing = false
    active = false
  }
}
