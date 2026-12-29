#if !os(tvOS)
  import AksaraKit
  import AksaraServices
  import AVKit
  import SwiftUI

  /// The video source stays mounted across skips. It sits behind the player
  /// so that PiP never captures the controls, the shelf or a sign-in sheet.
  #if os(macOS)
    import Synchronization

    struct PictureSource: NSViewRepresentable {
      let controller: PhonePicture
      func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let video = AVPlayerLayer()
        view.layer = video
        view.wantsLayer = true
        controller.layer = video
        return view
      }
      func updateNSView(_ view: NSView, context: Context) {
        if let window = view.window { controller.viewer = window }
      }
    }
  #else
    struct PictureSource: UIViewRepresentable {
      let controller: PhonePicture

      class Source: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
      }

      func makeUIView(context: Context) -> Source {
        let source = Source()
        source.isUserInteractionEnabled = false
        controller.layer = source.layer as? AVSampleBufferDisplayLayer
        return source
      }

      func updateUIView(_ source: Source, context: Context) {}
    }

    #if DEBUG && targetEnvironment(simulator)
      /// Exercise the exact video buffers even on simulators without a PiP host.
      struct PictureProof: UIViewRepresentable {
        let playback: ListeningSession
        final class Sample: PictureSource.Source {
          var loop: Task<Void, Never>?
        }
        func makeUIView(context: Context) -> Sample {
          let view = Sample()
          view.isAccessibilityElement = true
          view.accessibilityIdentifier = "picture-proof"
          let picture = PhonePicture()
          view.loop = Task { [weak view] in
            while let layer = view?.layer as? AVSampleBufferDisplayLayer, !Task.isCancelled {
              if layer.sampleBufferRenderer.isReadyForMoreMediaData,
                let frame = picture.frame(for: playback)
              {
                layer.sampleBufferRenderer.enqueue(frame)
              }
              do { try await Task.sleep(for: .milliseconds(83)) } catch { return }
            }
          }
          return view
        }
        func updateUIView(_ view: Sample, context: Context) {}
        static func dismantleUIView(_ view: Sample, coordinator: ()) { view.loop?.cancel() }
      }
    #endif

  #endif

  /// Background video cannot depend on a foreground MTKView. Render the
  /// small lyric print directly into pooled, sRGB, 16:9 video frames.
  struct PocketPrint: View {
    let playback: ListeningSession
    let feed: StageFeed?
    var presentationTime: Micros?
    var inkOnly = false
    var landscape: CGImage?

    var body: some View {
      ZStack {
        if !inkOnly { paper }
        if let feed, let now = presentationTime ?? feed.time(playback) {
          if inkOnly {
            paper.opacity(0.24)
          } else if let landscape {
            let elapsed = Double(now) / 1e6
            Image(decorative: landscape, scale: 1)
              .resizable().frame(width: 640, height: 360)
              .scaleEffect(feed.still ? 1 : 1.048 + 0.023 * sin(elapsed * 0.26))
              .offset(x: feed.still ? 0 : 7 * cos(elapsed * 0.21))
            paper.opacity(0.25)
          } else {
            let ink = StageColors(style: feed.style)
            let t = feed.still ? 0 : Double(now) / 1e6
            let center = UnitPoint(x: 0.24 + 0.19 * sin(t * 0.36), y: 0.15 + 0.13 * cos(t * 0.44))
            LinearGradient(
              colors: [ink.ground, ink.core, paper], startPoint: .topLeading,
              endPoint: .bottomTrailing)
            RadialGradient(
              colors: [ink.flame, .clear], center: center, startRadius: 0, endRadius: 470
            )
            .opacity(0.64)
            RadialGradient(
              colors: [ink.ice, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 330
            )
            .opacity(0.62)
            paper.opacity(feed.mode == .midnight ? 0.84 : 0.56)
          }
          if let score = feed.score, !score.indices(at: now).isEmpty {
            SingAlong(
              score: score, time: now, still: feed.still, large: true,
              active: score.indices(at: now), compact: true)
          } else {
            StageTitle(song: feed.song)
          }
        } else {
          AksaraMark().frame(width: 66, height: 66)
        }
      }.frame(width: 640, height: 360).clipped().environment(\.colorScheme, .dark)
    }
  }

  @MainActor @Observable
  final class PhonePicture: NSObject, AVPictureInPictureControllerDelegate {
    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    private(set) var running = false
    #if os(macOS)
      @ObservationIgnored weak var viewer: NSWindow?
      @ObservationIgnored weak var layer: AVPlayerLayer?
      @ObservationIgnored private var loop: AVPlayerLooper?
      @ObservationIgnored private var player: AVQueuePlayer?
    #else
      @ObservationIgnored weak var layer: AVSampleBufferDisplayLayer?
    #endif
    @ObservationIgnored private weak var session: ListeningSession?
    @ObservationIgnored private var pip: AVPictureInPictureController?
    @ObservationIgnored private var render: Task<Void, Never>?
    @ObservationIgnored private var pool: CVPixelBufferPool?
    #if os(iOS)
      @ObservationIgnored private var format: CMVideoFormatDescription?
      @ObservationIgnored private var paused = false
      @ObservationIgnored private var activated = false
    #endif

    @ObservationIgnored private var camera = StageFilm()
    private func paint(_ playback: ListeningSession) -> CVPixelBuffer? {
      if pool == nil {
        let attributes: [CFString: Any] = [
          kCVPixelBufferWidthKey: 640, kCVPixelBufferHeightKey: 360,
          kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
          kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
          kCVPixelBufferCGBitmapContextCompatibilityKey: true,
          kCVPixelBufferMetalCompatibilityKey: true,
        ]
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
      }
      var pixel: CVPixelBuffer?
      guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess,
        let pixel, let space = CGColorSpace(name: CGColorSpace.sRGB)
      else { return nil }
      CVBufferSetAttachment(pixel, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate)
      #if os(iOS)
        var metal = UIApplication.shared.applicationState == .active
        #if DEBUG && targetEnvironment(simulator)
          if previewArguments.contains("--background-print") { metal = false }
        #endif
      #else
        let metal = true
      #endif
      guard camera.paint(playback, pixel, at: nil, allowMetal: metal) else { return nil }
      return pixel
    }

    #if os(iOS)
      fileprivate func frame(for playback: ListeningSession) -> CMSampleBuffer? {
        guard let pixel = paint(playback) else { return nil }
        if format == nil {
          CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: nil, imageBuffer: pixel,
            formatDescriptionOut: &format)
        }
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(
          duration: CMTime(value: 1, timescale: 12),
          presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
          decodeTimeStamp: .invalid)
        var buffer: CMSampleBuffer?
        guard
          CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: pixel,
            formatDescription: format, sampleTiming: &timing, sampleBufferOut: &buffer) == noErr,
          let buffer
        else { return nil }
        buffer.sampleAttachments[0][.displayImmediately] = true
        return buffer
      }

    #endif

    func start(_ playback: ListeningSession) {
      guard !running else { return }
      guard Self.supported, let layer, layer.superlayer != nil, !layer.bounds.isEmpty else {
        playback.feedback = "Picture in Picture isn’t available on this display."
        return
      }
      session = playback
      #if os(macOS)
        playback.visible("lyrics-pip", true)
        if viewer == nil { viewer = NSApp.mainWindow }
        running = true
        render = Task { [weak self] in
          await self?.runFilm(playback, layer: layer)
        }
      #else
        do {
          let audio = AVAudioSession.sharedInstance()
          try audio.setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers)
          try audio.setActive(true)
          activated = true
        } catch {
          finish("Couldn’t start Picture in Picture with the current audio output.")
          return
        }
        runSamples(playback, layer: layer)
      #endif
    }

    #if os(macOS)
      /// AVKit owns video playback even when the gallery is occluded or minimized.
      /// PictureClock is a silent, 20 fps timing track. The compositor replaces
      /// every frame with the most recent complete stage, including on loop boundaries.
      /// Only the clock is on disk. Song data and rendered frames stay in memory.
      private func runFilm(_ playback: ListeningSession, layer: AVPlayerLayer) async {
        let failure = "Couldn’t start the gallery video. Open the player and try again."
        guard let url = Bundle.main.url(forResource: "PictureClock", withExtension: "m4v"),
          let first = paint(playback)
        else {
          finish(failure)
          return
        }
        let latest = Mutex(CIImage(cvPixelBuffer: first))
        let source = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: source)
        do {
          item.videoComposition = try await AVVideoComposition.videoComposition(
            with: source,
            applyingCIFiltersWithHandler: { request in
              let frame = latest.withLock { $0 }
              request.finish(with: frame, context: nil)
            })
        } catch {
          if !Task.isCancelled { finish(failure) }
          return
        }
        guard !Task.isCancelled, running else { return }
        let queue = AVQueuePlayer()
        queue.allowsExternalPlayback = false
        queue.isMuted = true
        queue.preventsDisplaySleepDuringVideoPlayback = false
        queue.automaticallyWaitsToMinimizeStalling = false
        player = queue
        loop = AVPlayerLooper(player: queue, templateItem: item)
        layer.player = queue
        guard let controller = AVPictureInPictureController(playerLayer: layer)
        else {
          finish(failure)
          return
        }
        controller.requiresLinearPlayback = true
        controller.delegate = self
        pip = controller
        queue.play()
        let began = uptime()
        var starting = false
        var opened = false
        while running && !Task.isCancelled {
          guard loop?.status != .failed, queue.status != .failed,
            queue.currentItem?.status != .failed, let frame = paint(playback)
          else {
            finish(failure)
            return
          }
          latest.withLock { $0 = CIImage(cvPixelBuffer: frame) }
          if !starting && layer.isReadyForDisplay && controller.isPictureInPicturePossible {
            starting = true
            controller.startPictureInPicture()
          }
          if controller.isPictureInPictureActive { opened = true }
          if !opened && uptime() - began > 7_000_000 {
            finish(failure)
            return
          }
          do {
            try await Task.sleep(for: .milliseconds(playback.track?.playing == true ? 48 : 180))
          } catch { return }
        }
      }
    #else
      private func runSamples(_ playback: ListeningSession, layer: AVSampleBufferDisplayLayer) {
        let controller = AVPictureInPictureController(
          contentSource:
            .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
        controller.requiresLinearPlayback = true
        controller.delegate = self
        pip = controller
        paused = playback.track?.playing != true
        running = true
        render = Task { [weak self, weak controller, weak layer] in
          let began = uptime()
          var starting = false
          var opened = false
          while let self, let controller, let layer, self.running, !Task.isCancelled {
            let renderer = layer.sampleBufferRenderer
            if renderer.requiresFlushToResumeDecoding || renderer.status == .failed {
              renderer.flush()
            }
            if renderer.isReadyForMoreMediaData {
              guard let buffer = self.frame(for: playback) else {
                self.finish("Couldn’t create the lyrics video.")
                return
              }
              renderer.enqueue(buffer)
            }
            let paused = playback.track?.playing != true
            if self.paused != paused {
              self.paused = paused
              controller.invalidatePlaybackState()
            }
            if !starting && layer.isReadyForDisplay && controller.isPictureInPicturePossible {
              starting = true
              controller.startPictureInPicture()
            }
            if controller.isPictureInPictureActive { opened = true }
            if !opened && uptime() - began > 5_000_000 {
              self.finish("Picture in Picture didn’t start. Keep the player open and try again.")
              return
            }
            do {
              try await Task.sleep(for: .milliseconds(paused && starting ? 200 : 83))
            } catch { return }
          }
        }
      }

    #endif

    func stop() {
      if let pip, pip.isPictureInPictureActive { pip.stopPictureInPicture() } else { finish(nil) }
    }

    private func finish(_ message: String?) {
      render?.cancel()
      render = nil
      running = false
      pip?.delegate = nil
      pip = nil
      pool = nil
      camera = StageFilm()
      #if os(macOS)
        player?.pause()
        layer?.player = nil
        loop?.disableLooping()
        loop = nil
        player?.removeAllItems()
        player = nil
        session?.visible("lyrics-pip", false)
      #else
        format = nil
        layer?.sampleBufferRenderer.flush(removingDisplayedImage: true)
        if activated {
          try? AVAudioSession.sharedInstance().setActive(
            false, options: .notifyOthersOnDeactivation)
          activated = false
        }
      #endif
      if let message { session?.feedback = message }
      session = nil
    }

    func pictureInPictureControllerDidStopPictureInPicture(
      _ controller: AVPictureInPictureController
    ) {
      if controller === pip { finish(nil) }
    }
    func pictureInPictureController(
      _ controller: AVPictureInPictureController,
      failedToStartPictureInPictureWithError error: Error
    ) {
      if controller === pip {
        finish("Picture in Picture is unavailable. Try again from the player.")
      }
    }
    func pictureInPictureController(
      _ controller: AVPictureInPictureController,
      restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
        @escaping (Bool) -> Void
    ) {
      #if os(macOS)
        NSApp.activate(ignoringOtherApps: true)
        let window = viewer ?? NSApp.windows.first(where: { $0.canBecomeMain })
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
      #endif
      completionHandler(true)
    }
  }

  #if os(iOS)
    extension PhonePicture: AVPictureInPictureSampleBufferPlaybackDelegate {
      func pictureInPictureControllerTimeRangeForPlayback(
        _ controller: AVPictureInPictureController
      )
        -> CMTimeRange
      {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
      }
      func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController)
        -> Bool
      {
        paused
      }
      func pictureInPictureController(
        _ controller: AVPictureInPictureController, setPlaying playing: Bool
      ) {
        guard let session, let track = session.track, track.playing != playing else { return }
        let command: PlaybackCommand = playing ? .play : .pause
        if session.canControl, track.allows(command) {
          session.send(command, song: track.song)
        } else {
          controller.invalidatePlaybackState()
        }
      }
      func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
      ) {}
      func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime, completion: @escaping () -> Void
      ) {
        completion()
      }
    }
  #endif
#endif
