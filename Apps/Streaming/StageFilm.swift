#if !os(tvOS)
  import AksaraKit
  import AVKit
  import Metal
  import SwiftUI

  /// Renders only Aksara's own visuals. No audio capture, window readback,
  /// or access to whatever else is being shown on the device.
  @MainActor final class StageFilm {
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

    #if os(iOS)
      private var plate: (place: Int, image: CGImage)?

      private func landscape(_ feed: StageFeed?) -> CGImage? {
        guard let feed, feed.mode == .world else { return nil }
        let place = feed.style.pair.world.rawValue
        if plate?.place != place {
          plate = nil
          guard
            let file = Bundle.main.url(
              forResource: String(place), withExtension: "jpg", subdirectory: "Worlds"),
            let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
          else { return nil }
          plate = (place, image)
        }
        return plate?.image
      }
    #endif

    func paint(
      _ playback: ListeningSession, _ buffer: CVPixelBuffer, at time: Micros?,
      allowMetal: Bool = true
    ) -> Bool {
      let feed = StageOutput.shared.feed
      func fallback() -> Bool {
        var print = PocketPrint(playback: playback, feed: feed, presentationTime: time)
        #if os(iOS)
          print.landscape = landscape(feed)
        #endif
        return draw(print, into: buffer)
      }
      guard allowMetal, let feed, let now = time ?? feed.time(playback), LetterView.available
      else { return fallback() }
      guard let empty = Score.instrumental else { return fallback() }
      let score = feed.score ?? empty
      let active = score.indices(at: now)
      let overlay =
        feed.reading || feed.still || feed.score == nil || active.count > 1
        || active.first.map { !Choreography.eligible(score.cues[$0]) } == true
      if overlay && feed.mode != .world { return fallback() }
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
        score: overlay ? empty : score, active: overlay ? nil : active.first,
        time: now, style: design, colors: colors, mode: feed.mode, controls: false, large: true,
        settled: overlay, still: feed.still, world: design.pair.world, failedCue: .constant(nil))
      guard withExtendedLifetime(surface, { view.render(stage, into: texture) })
      else { return fallback() }
      if overlay {
        // Long, overlapping and read-along lines keep their actual World behind them.
        return draw(
          PocketPrint(playback: playback, feed: feed, presentationTime: now, inkOnly: true),
          into: buffer)
      }
      return true
    }
  }
#endif
