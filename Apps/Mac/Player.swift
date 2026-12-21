import AVFoundation
import AksaraKit
import CoreAudio
import CryptoKit
import SwiftUI

@Observable @MainActor final class Player {
  private let audio = AVPlayer()
  #if AKSARA_PLAYBACK_TEST
    init() { audio.isMuted = true }
  #endif
  private var observer: Any?
  private var notices = [NSObjectProtocol]()
  private var observations = [NSKeyValueObservation]()
  private var job: Task<Void, Never>?
  private var preload: Task<Track.Loaded, Error>?
  private var scope: URL?
  private(set) var tracks = [Track]()
  private(set) var index = 0
  private(set) var loaded: Track.Loaded?
  private(set) var timeline = Timeline()
  private(set) var wantsPlay = false
  private(set) var begun = false
  private(set) var demo = true
  private(set) var epoch: Micros = 0
  private var sequence: Micros = 0
  private var generation = UUID()
  private var seeking = false
  var message = "Preparing the queue…"
  var pausedAt = uptime()
  var route = AudioDeviceID(0)
  private var routeKey: String?
  var delay = 0.0 {
    didSet { if let routeKey { UserDefaults.standard.set(delay, forKey: routeKey) } }
  }
  var position: Double { Double(timeline.last?.position ?? 0) / 1e6 }
  var duration: Double { Double(loaded?.duration ?? 0) / 1e6 }
  var title: String { tracks.indices.contains(index) ? tracks[index].title : "Aksara" }
  var broadcast: ((AksaraKit.Anchor?, Track.Loaded?) -> Void)?
  var allowRelay = false { didSet { publish() } }
  private var lastSent: Micros = 0

  func restore() {
    if let bookmark = UserDefaults.standard.data(forKey: "library") {
      var stale = false
      if let url = try? URL(
        resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil,
        bookmarkDataIsStale: &stale), !stale
      {
        open(url)
        return
      }
      message = "Choose your music folder again."
    } else {
      open(nil)
    }
  }
  func open(_ folder: URL?, remember: Bool = true) {
    reset()
    scope?.stopAccessingSecurityScopedResource()
    scope = nil
    tracks = []
    index = 0
    begun = false
    wantsPlay = false
    allowRelay = false
    demo = folder == nil
    if let folder {
      guard folder.startAccessingSecurityScopedResource() else {
        message = "Choose your music folder again."
        return
      }
      scope = folder
      let bookmark = try? folder.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil, relativeTo: nil)
      UserDefaults.standard.set(bookmark, forKey: "library")
    } else if remember {
      UserDefaults.standard.removeObject(forKey: "library")
    }
    guard let url = folder ?? Bundle.main.resourceURL?.appendingPathComponent("Samples") else {
      return
    }
    message = "Reading folder…"
    job = Task {
      let items = try? await Track.scan(url)
      guard !Task.isCancelled else { return }
      guard let items, !items.isEmpty else {
        message = "No supported audio. Choose another folder."
        return
      }
      tracks = items
      select(0, play: false)
    }
  }
  func close() {
    reset()
    scope?.stopAccessingSecurityScopedResource()
    scope = nil
  }
  private func reset() {
    generation = UUID()
    job?.cancel()
    preload?.cancel()
    preload = nil
    if let observer {
      audio.removeTimeObserver(observer)
      self.observer = nil
    }
    for notice in notices { NotificationCenter.default.removeObserver(notice) }
    notices = []
    observations = []
    audio.pause()
    audio.replaceCurrentItem(with: nil)
    loaded = nil
    timeline = Timeline()
    seeking = false
    epoch += 1
    publish()
  }
  func select(_ n: Int, play: Bool) {
    let warm = n == index + 1 ? preload : nil
    if warm != nil { preload = nil }
    reset()
    guard tracks.indices.contains(n) else {
      wantsPlay = false
      begun = false
      index = 0
      message = "End of queue"
      return
    }
    index = n
    wantsPlay = play
    begun = begun || play
    let item = tracks[n]
    let id = generation
    message = "Preparing audio…"
    job = Task {
      do {
        let song: Track.Loaded
        if let warm { song = try await warm.value } else { song = try await item.load() }
        guard id == generation else { return }
        self.loaded = song
        message = song.score == nil ? "No reliable timed text" : "Local timed text"
        if tracks.indices.contains(n + 1) {
          let next = tracks[n + 1]
          preload = Task { try await next.load() }
        }
        attach(AVPlayerItem(url: item.url), id: id)
      } catch {
        guard id == generation else { return }
        skipDamaged()
      }
    }
  }
  private func skipDamaged() {
    if index + 1 < tracks.count {
      select(index + 1, play: wantsPlay)
    } else {
      reset()
      wantsPlay = false
      begun = false
      message = "No more playable files."
    }
  }
  private func attach(_ item: AVPlayerItem, id: UUID) {
    audio.replaceCurrentItem(with: item)
    for event in [
      AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification,
      AVPlayerItem.timeJumpedNotification,
    ] {
      notices.append(
        NotificationCenter.default.addObserver(forName: event, object: item, queue: .main) {
          [weak self] _ in
          MainActor.assumeIsolated {
            guard let self, self.generation == id else { return }
            if event == AVPlayerItem.timeJumpedNotification {
              self.sample(immediate: true)
            } else if event == AVPlayerItem.failedToPlayToEndTimeNotification {
              self.skipDamaged()
            } else {
              self.select(self.index + 1, play: true)
            }
          }
        })
    }
    observations = [
      item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
        Task { @MainActor in
          guard let self, self.generation == id else { return }
          if self.audio.currentItem?.status == .failed {
            self.skipDamaged()
          } else {
            self.sample(immediate: true)
          }
        }
      },
      audio.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
        Task { @MainActor in
          guard let self, self.generation == id else { return }
          self.sample(immediate: true)
        }
      },
    ]
    observer = audio.addPeriodicTimeObserver(
      forInterval: CMTime(value: 1, timescale: 5), queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { if self?.generation == id { self?.sample() } }
    }
    if wantsPlay { audio.play() }
    sample(immediate: true)
  }
  private func checkRoute() {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var output: AudioDeviceID = 0
    var bytes = UInt32(MemoryLayout<AudioDeviceID>.size)
    if AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &bytes, &output) == noErr,
      route != output
    {
      route = output
      // A HAL object ID is temporary. Scope the correction to the stable device UID.
      var property = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
      var uid: Unmanaged<CFString>?
      var length = UInt32(MemoryLayout.size(ofValue: uid))
      routeKey = nil
      if AudioObjectGetPropertyData(output, &property, 0, nil, &length, &uid) == noErr, let uid {
        let name = uid.takeRetainedValue() as String
        routeKey = "local.mac." + Data(SHA256.hash(data: Data(name.utf8))).base64EncodedString()
      }
      delay = min(4000, max(-1000, routeKey.map { UserDefaults.standard.double(forKey: $0) } ?? 0))
      epoch += 1
      timeline = Timeline()
    }
  }
  func wakeFromSleep() {
    timeline = Timeline()
    epoch += 1
    sample(immediate: true)
  }
  func sample(immediate: Bool = false) {
    guard let loaded, !seeking else { return }
    let time = audio.currentTime()
    guard time.isNumeric else { return }
    checkRoute()
    let now = uptime()
    let playing = audio.timeControlStatus == .playing
    sequence += 1
    let position = min(
      loaded.duration, max(0, time.convertScale(1_000_000, method: .roundHalfAwayFromZero).value))
    if timeline.last?.playing != playing { pausedAt = now }
    timeline.push(
      Anchor(
        epoch: epoch, sequence: sequence, host: now, position: position, duration: loaded.duration,
        playing: playing, error: 200_000))
    if immediate || now - lastSent >= 900_000 { publish() }
  }
  func publish() {
    lastSent = uptime()
    let rights: Permission = [.display, .relay]
    let consent: Permission = demo || allowRelay ? rights : [.display]
    let eligible = rights.allowed(lyrics: rights, consent: consent, fresh: begun, trusted: true)
      .contains(.relay)
    broadcast?(eligible ? timeline.last : nil, eligible ? loaded : nil)
  }
  func toggle() {
    guard loaded != nil else {
      if tracks.indices.contains(index) { select(index, play: true) }
      return
    }
    begun = true
    wantsPlay.toggle()
    if wantsPlay { audio.play() } else { audio.pause() }
    sample(immediate: true)
  }
  private var seekID = UUID()
  func seek(_ seconds: Double) {
    guard loaded != nil else { return }
    begun = true
    seeking = true
    seekID = UUID()
    let current = seekID
    let id = generation
    let target = CMTime(seconds: min(duration, max(0, seconds)), preferredTimescale: 1_000_000)
    audio.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.generation == id, self.seekID == current else { return }
        self.seeking = false
        self.sample(immediate: true)
      }
    }
  }
}

#if DEBUG
  extension Player {
    // Launch with --verify-studies. Only the bundled sketches ever enter this test.
    func verify() async {
      audio.isMuted = true
      open(nil, remember: false)
      func report(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
      }
      func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
      func render(_ label: String, _ size: CGSize, _ time: Micros) {
        let content = Stage(score: loaded?.score, time: time, opening: label == "Opening").frame(
          width: size.width, height: size.height)
        let image = ImageRenderer(content: content)
        if let cg = image.cgImage,
          let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        {
          let url = FileManager.default.temporaryDirectory.appendingPathComponent(label + ".png")
          do {
            try data.write(to: url)
            report(url.path)
          } catch { report("image error") }
        }
      }
      await wait(2)
      let wide = CGSize(width: 1100, height: 690)
      render("Opening", wide, 0)
      render("Tide", wide, 2_000_000)
      render("Han", CGSize(width: 393, height: 852), 11_000_000)
      render("Return", wide, 30_800_000)
      toggle()
      await wait(2)
      toggle()
      report("paused \(position)")
      seek(30.25)
      await wait(1)
      report("seek \(position) index \(loaded?.score?.indices(at:Micros(position*1e6)) ?? [])")
      seek(0)
      await wait(0.5)
      toggle()
      var previous = -1
      for _ in 0..<205 {
        await wait(0.5)
        if index != previous && loaded != nil {
          report("track \(index) \(loaded?.score?.family.rawValue ?? "missing") \(position)")
          render("Track\(index)", wide, 3_000_000)
          previous = index
        }
        if !begun { break }
      }
      report("finished \(message)")
      close()
      NSApp.terminate(nil)
    }
  }
#endif
