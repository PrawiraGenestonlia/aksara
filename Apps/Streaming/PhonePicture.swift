#if !os(tvOS)
  import AksaraKit
  import AksaraServices
  import AVKit
  import SwiftUI

  /// The video source stays mounted across skips. It sits behind the player
  /// so that PiP never captures the controls, the shelf or a sign-in sheet.
  #if os(macOS)
    struct PictureSource: NSViewRepresentable {
      let controller: PhonePicture
      func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let video = AVSampleBufferDisplayLayer()
        video.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(video)
        controller.layer = video
        return view
      }
      func updateNSView(_ view: NSView, context: Context) {
        controller.layer?.frame = view.bounds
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

    var body: some View {
      ZStack {
        paper
        if let feed, let now = presentationTime ?? feed.time(playback) {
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
      }.frame(width: 640, height: 360).preferredColorScheme(.dark)
    }
  }

  @MainActor @Observable
  final class PhonePicture: NSObject,
    AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate
  {
    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    private(set) var running = false
    @ObservationIgnored weak var layer: AVSampleBufferDisplayLayer?
    @ObservationIgnored private weak var session: ListeningSession?
    @ObservationIgnored private var pip: AVPictureInPictureController?
    @ObservationIgnored private var render: Task<Void, Never>?
    @ObservationIgnored private var pool: CVPixelBufferPool?
    @ObservationIgnored private var format: CMVideoFormatDescription?
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var activated = false

    #if os(macOS)
      @ObservationIgnored private var camera = MacFilm()
    #endif
    fileprivate func frame(for playback: ListeningSession) -> CMSampleBuffer? {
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
      #if os(macOS)
        guard camera.paint(playback, pixel, at: nil) else { return nil }
      #else
        guard CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess else { return nil }
        do {
          defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
          guard
            let context = CGContext(
              data: CVPixelBufferGetBaseAddress(pixel), width: 640, height: 360,
              bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: space,
              bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                | CGImageAlphaInfo.premultipliedFirst.rawValue)
          else { return nil }
          let image = ImageRenderer(
            content: PocketPrint(playback: playback, feed: StageOutput.shared.feed))
          image.render { _, draw in draw(context) }
        }
      #endif
      if format == nil {
        CMVideoFormatDescriptionCreateForImageBuffer(
          allocator: nil, imageBuffer: pixel,
          formatDescriptionOut: &format)
      }
      guard let format else { return nil }
      var timing = CMSampleTimingInfo(
        duration: CMTime(value: 1, timescale: 12),
        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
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

    func start(_ playback: ListeningSession) {
      guard !running else { return }
      guard Self.supported, let layer, layer.superlayer != nil, !layer.bounds.isEmpty else {
        playback.feedback = "Picture in Picture isn’t available on this display."
        return
      }
      session = playback
      #if os(macOS)
        playback.visible("lyrics-pip", true)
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

      #endif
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
        while let self, let controller, let layer, self.running, !Task.isCancelled {
          let renderer = layer.sampleBufferRenderer
          if renderer.requiresFlushToResumeDecoding { renderer.flush() }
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
          if !starting && controller.isPictureInPicturePossible {
            starting = true
            controller.startPictureInPicture()
          }
          if !controller.isPictureInPictureActive && uptime() - began > 5_000_000 {
            self.finish("Picture in Picture didn’t start. Keep the player open and try again.")
            return
          }
          do {
            try await Task.sleep(for: .milliseconds(paused && starting ? 200 : 83))
          } catch { return }
        }
      }
    }

    func stop() {
      if let pip, pip.isPictureInPictureActive { pip.stopPictureInPicture() } else { finish(nil) }
    }

    private func finish(_ message: String?) {
      render?.cancel()
      render = nil
      running = false
      pip?.delegate = nil
      pip = nil
      layer?.sampleBufferRenderer.flush(removingDisplayedImage: true)
      pool = nil
      format = nil
      #if os(macOS)
        session?.visible("lyrics-pip", false)
        camera = MacFilm()
      #else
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
        NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
      #endif
      completionHandler(true)
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController)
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
