#if os(macOS)
  import AksaraKit
  import AVKit
  import Metal
  import SwiftUI

  /// Renders only Aksara's own visuals. No audio capture, window readback,
  /// or access to whatever else is being shown on the Mac.
  @MainActor final class MacFilm {
    private var view: LetterView?
    private var cache: CVMetalTextureCache?

    private func draw<V: View>(_ content: V, into pixel: CVPixelBuffer) -> Bool {
      guard CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess else { return false }
      defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
      let width = CVPixelBufferGetWidth(pixel)
      let height = CVPixelBufferGetHeight(pixel)
      guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: CVPixelBufferGetBaseAddress(pixel), width: width, height: height,
          bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: space,
          bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue)
      else { return false }
      context.scaleBy(x: Double(width) / 640, y: Double(height) / 360)
      let renderer = ImageRenderer(content: content.frame(width: 640, height: 360))
      renderer.render { _, draw in draw(context) }
      return true
    }

    func paint(_ playback: ListeningSession, _ buffer: CVPixelBuffer, at time: Micros?) -> Bool {
      let feed = StageOutput.shared.feed
      func fallback() -> Bool {
        draw(PocketPrint(playback: playback, feed: feed, presentationTime: time), into: buffer)
      }
      guard let feed, let now = time ?? feed.time(playback), let score = feed.score,
        !feed.reading, !feed.still, LetterView.available
      else { return fallback() }
      let active = score.indices(at: now)
      guard active.count <= 1, active.first.map({ Choreography.eligible(score.cues[$0]) }) ?? true
      else { return fallback() }
      if view == nil { view = LetterView() }
      guard let view, let gpu = view.device else { return fallback() }
      if cache == nil { CVMetalTextureCacheCreate(nil, nil, gpu, nil, &cache) }
      let design = feed.mode == .world ? feed.style.forWorld() : feed.style
      let inks = StageColors(style: design)
      let colors = feed.mode == .midnight ? inks.warmed() : inks
      if feed.mode != .world {
        let arc = score.journey.frame(at: now)
        let backdrop = ZStack {
          ChromaticField(
            design: design, time: Double(now) / 1e6, inks: colors,
            breath: 0, opening: arc.light)
          (colors.daylight ? inks.ground : paper).opacity(feed.mode == .midnight ? 0.72 : 0.34)
        }
        guard draw(backdrop, into: buffer) else { return fallback() }
      }
      var surface: CVMetalTexture?
      let flags = [kCVMetalTextureUsage: MTLTextureUsage.renderTarget.rawValue] as CFDictionary
      guard let cache,
        CVMetalTextureCacheCreateTextureFromImage(
          nil, cache, buffer, flags, .bgra8Unorm,
          CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &surface)
          == kCVReturnSuccess,
        let surface, let texture = CVMetalTextureGetTexture(surface)
      else { return fallback() }
      let stage = KineticType(
        score: score, active: active.first, time: now, style: design,
        colors: colors, mode: feed.mode, controls: false, large: true, settled: false,
        still: false, world: design.pair.world, failedCue: .constant(nil))
      let rendered = withExtendedLifetime(surface) { view.render(stage, into: texture) }
      return rendered || fallback()
    }
  }

  /// Keep AVKit attached to a real video layer for the lifetime of a route.
  struct CastSurface: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView {
      let view = NSView()
      view.layer = AVPlayerLayer(player: player)
      view.wantsLayer = true
      return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
  }

  private struct ScreenPicker: NSViewRepresentable {
    let cast: MacAirPlay
    func makeNSView(context: Context) -> AVRoutePickerView {
      let picker = AVRoutePickerView()
      picker.player = cast.player
      picker.isRoutePickerButtonBordered = false
      picker.setRoutePickerButtonColor(.white, for: .normal)
      picker.setAccessibilityLabel("AirPlay")
      picker.toolTip = "Choose an AirPlay screen"
      return picker
    }
    func updateNSView(_ picker: AVRoutePickerView, context: Context) {}
  }

  struct AirPlayControl: View {
    let playback: ListeningSession
    let cast: MacAirPlay
    var body: some View {
      HStack(spacing: 6) {
        if cast.running {
          if cast.ready {
            Text(StageOutput.shared.external ? "On AirPlay" : "AirPlay")
            ScreenPicker(cast: cast).frame(width: 44, height: 44)
          } else {
            ProgressView().controlSize(.small)
            Text("Preparing video…")
          }
          Button {
            cast.stop()
          } label: {
            Image(systemName: "stop.circle").frame(width: 36, height: 44)
          }.tabStyle().accessibilityLabel("Stop AirPlay").help("Stop sending lyrics")
        } else {
          Button {
            cast.start(playback)
          } label: {
            Label("AirPlay", systemImage: "airplayvideo").frame(minHeight: 44)
          }.tabStyle().help("Prepare the lyrics video for AirPlay")
        }
      }
    }
  }

  /// AVRoutePickerView routes a playable video asset on macOS. Keep at most
  /// two short silent movies queued, restarting at the selected player’s clock on a seek.
  @MainActor @Observable final class MacAirPlay {
    let player = AVQueuePlayer()
    private(set) var running = false
    private(set) var ready = false
    private var task: Task<Void, Never>?
    private weak var session: ListeningSession?
    private var film = MacFilm()
    private var clips = [Clip]()
    private struct Clip {
      let item: AVPlayerItem
      let url: URL
      let start: Micros
    }
    private let duration: Micros = 15_000_000
    private let fps = 15
    private enum Failure: Error { case video }

    init() {
      player.allowsExternalPlayback = true
      player.automaticallyWaitsToMinimizeStalling = false
      player.actionAtItemEnd = .advance
      player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    }

    func start(_ playback: ListeningSession) {
      guard !running, let feed = StageOutput.shared.feed, feed.time(playback) != nil else { return }
      session = playback
      playback.visible("lyrics-screen", true)
      let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("Aksara-Video-" + UUID().uuidString, isDirectory: true)
      running = true
      task = Task {
        do {
          try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
          try await play(playback, directory: dir)
        } catch {
          if !Task.isCancelled {
            playback.feedback = "Couldn’t prepare the AirPlay video. Try again from the player."
            stop()
          }
        }
        try? FileManager.default.removeItem(at: dir)
      }
    }

    private func clear() {
      player.pause()
      player.removeAllItems()
      for clip in clips { try? FileManager.default.removeItem(at: clip.url) }
      clips.removeAll()
      ready = false
    }

    func stop() {
      guard running else { return }
      task?.cancel()
      task = nil
      clear()
      film = MacFilm()
      StageOutput.shared.external = false
      running = false
      session?.visible("lyrics-screen", false)
      session = nil
    }

    private func play(_ playback: ListeningSession, directory: URL) async throws {
      var last: StageFeed?
      var wasRouted = false
      var lastCorrection: Micros = 0
      var idle = uptime()
      while !Task.isCancelled {
        let routed = player.isExternalPlaybackActive
        if routed {
          wasRouted = true
          idle = uptime()
        }
        if wasRouted && !routed && uptime() - idle > 5_000_000 {
          stop()
          return
        }
        if !wasRouted && uptime() - idle > 60_000_000 {
          stop()
          return
        }
        if StageOutput.shared.external != routed { StageOutput.shared.external = routed }
        guard let feed = StageOutput.shared.feed, let now = feed.time(playback) else {
          if !clips.isEmpty { clear() }
          last = nil
          try await Task.sleep(for: .milliseconds(120))
          continue
        }
        if last != feed {
          clear()
          last = feed
        }
        while let first = clips.first, first.item !== player.currentItem {
          try? FileManager.default.removeItem(at: first.url)
          clips.removeFirst()
        }
        let playing = playback.track?.playing == true
        if let clip = clips.first {
          if clip.item.status == .failed { throw Failure.video }
          if clip.item.status == .readyToPlay {
            let offset = now - clip.start
            if offset < -350_000 || offset > duration + 350_000 {
              clear()
              continue
            }
            let drift = Double(offset) / 1e6 - clip.item.currentTime().seconds
            if !ready || (abs(drift) > 0.42 && uptime() - lastCorrection > 2_500_000) {
              lastCorrection = uptime()
              let time = CMTime(value: max(0, offset), timescale: 1_000_000)
              await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
              try Task.checkCancellation()
              ready = true
            }
            if playing && player.rate == 0 { player.play() }
            if !playing && player.rate != 0 { player.pause() }
          }
        }
        if clips.isEmpty || clips.count == 1 && ready && playing && now - clips[0].start > 4_000_000
        {
          let start = clips.last.map { $0.start + duration } ?? now
          let url = directory.appendingPathComponent(UUID().uuidString + ".mp4")
          let success = try await write(url, start: start, feed: feed, playback: playback)
          try Task.checkCancellation()
          guard success, StageOutput.shared.feed == feed, feed.time(playback) != nil else {
            try? FileManager.default.removeItem(at: url)
            continue
          }
          let item = AVPlayerItem(url: url)
          guard player.canInsert(item, after: nil) else { throw Failure.video }
          player.insert(item, after: nil)
          clips.append(.init(item: item, url: url, start: start))
        }
        try await Task.sleep(for: .milliseconds(110))
      }
    }

    private func write(_ url: URL, start: Micros, feed: StageFeed, playback: ListeningSession)
      async throws -> Bool
    {
      let writer = try AVAssetWriter(url: url, fileType: .mp4)
      let width = 960
      let height = 540
      let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
          AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
          AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 3_800_000,
            AVVideoMaxKeyFrameIntervalKey: fps, AVVideoAllowFrameReorderingKey: false,
          ],
        ])
      let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
          kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
          kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
          kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
          kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
      guard writer.canAdd(input) else { throw Failure.video }
      writer.add(input)
      guard writer.startWriting() else { throw Failure.video }
      writer.startSession(atSourceTime: .zero)
      defer { if writer.status == .writing { writer.cancelWriting() } }
      guard let pool = adaptor.pixelBufferPool else { throw Failure.video }
      let began = uptime()
      for frame in 0..<(fps * Int(duration / 1_000_000)) {
        try Task.checkCancellation()
        guard StageOutput.shared.feed == feed, feed.time(playback) != nil else { return false }
        if player.isExternalPlaybackActive && !StageOutput.shared.external {
          StageOutput.shared.external = true
        }
        while !input.isReadyForMoreMediaData {
          guard writer.status == .writing, uptime() - began < 8_000_000 else { throw Failure.video }
          try await Task.sleep(for: .milliseconds(4))
        }
        let pts = CMTime(value: Int64(frame), timescale: Int32(fps))
        let sent: Bool = autoreleasepool {
          var pixel: CVPixelBuffer?
          guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess,
            let pixel,
            film.paint(playback, pixel, at: start + Micros(frame) * 1_000_000 / Micros(fps))
          else { return false }
          return adaptor.append(pixel, withPresentationTime: pts)
        }
        guard sent else { throw Failure.video }
        if clips.isEmpty { await Task.yield() } else { try await Task.sleep(for: .milliseconds(4)) }
      }
      input.markAsFinished()
      writer.endSession(atSourceTime: CMTime(value: duration, timescale: 1_000_000))
      await writer.finishWriting()
      guard writer.status == .completed else { throw Failure.video }
      return true
    }
  }
#endif
