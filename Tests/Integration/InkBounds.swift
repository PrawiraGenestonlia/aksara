import AksaraKit
import Foundation
import Metal

/// Includes perspective, folds and pressure, which the typography bounding box alone cannot see.
@main struct InkBounds {
  @MainActor static func main() throws {
    typealias V = SIMD4<Float>
    let device = MTLCreateSystemDefaultDevice()!
    let queue = device.makeCommandQueue()!
    let lib = try device.makeLibrary(URL: URL(fileURLWithPath: CommandLine.arguments[1]))
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = lib.makeFunction(name: "letterVertex")
    descriptor.fragmentFunction = lib.makeFunction(name: "letterFragment")
    let color = descriptor.colorAttachments[0]!
    color.pixelFormat = .bgra8Unorm
    color.isBlendingEnabled = true
    color.sourceAlphaBlendFactor = .one
    color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    descriptor.vertexFunction = lib.makeFunction(name: "connectionVertex")
    descriptor.fragmentFunction = lib.makeFunction(name: "connectionFragment")
    let bridge = try device.makeRenderPipelineState(descriptor: descriptor)
    var frames = 0
    var violations = 0
    var missing = 0
    var comparisons = 0
    var jumps = 0
    var worstChange = 0.0
    let score = try Importer.read(
      """
      [00:00]in the half dark
      [00:04]燈火落在水面上
      [00:08]Evening
      [00:12]Still waiting at the far end of the platform
      [00:16]Uncharacteristically
      [00:20]穿越城市，看見遠方的黎明
      """, duration: 24_000_000)
    let plates = Edition.allCases.map { ($0, -1) } + ScenePair.all.map { ($0.worldPrint, $0.id) }
    // Compare glyph coverage 10 µs either side of the gesture switch and
    // release. On short lines the staggered turn can outlast the release.
    var boundaries: [V] = []
    for duration: Float in [1.4, 2, 4] {
      let release = duration * 0.128
      for edge in [duration * 0.5, duration - release] {
        for offset: Float in [-0.00001, 0.00001] {
          boundaries.append(V(edge + offset, duration, duration * 0.225, release))
        }
      }
    }
    for (w, h) in [(640, 360), (180, 390), (420, 320)] {
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
      d.storageMode = .shared
      d.usage = .renderTarget
      let texture = device.makeTexture(descriptor: d)!
      let unit = Float(min(w, h))
      let screen = V(Float(w) / unit, Float(h) / unit, unit, 1)
      var bytes = [UInt8](repeating: 0, count: w * h * 4)
      var previous = bytes
      var safe = 1.0
      for (edition, location) in plates {
        for k in 0..<3 {
          try autoreleasepool {
            let seed = edition.rawValue * 7 + k
            let i = (edition.rawValue / 2 + k * 2) % score.cues.count
            let plan = Choreography(
              cue: score.cues[i], line: score.reading.lines[i], section: .chorus, seed: seed)
            let layout = Typesetter(
              cue: score.cues[i], plan: plan, section: .chorus, extent: CGSize(width: w, height: h),
              large: k != 1, controls: k == 1, mode: location >= 0 ? .world : .gallery, seed: seed,
              edition: edition,
              accent: k == 1 ? .plain : .returnPhrase, place: location)
            guard let phrase = PrintedPhrase(layout, device: device) else {
              missing += 1
              return
            }
            let surface =
              location < 0
              ? (edition == .fan ? 4 : 0) + 16 * (edition.rawValue + 1) : 4096 * (location + 1)
            let flags =
              surface + (plan.han ? 8 : 0)
              + (phrase.stacked ? 2048 : 0)
            // Probe both seams, in addition to the unjoined entrance, reading
            // pose and exit. Hit all seven opaque passages and both directions.
            let phases: [Float] = [0.18, 0.43, 1.25, 2.55, 3.85, 0, 0.088, 0.27, 3.82, 3.94, 3.999]
            let timings = phases.map { V($0, 4, Float(plan.enter), Float(plan.release)) }
            for (tick, timing) in (timings + boundaries).enumerated() {
              let elapsed = timing.x
              let comparing = tick >= phases.count
              let attached = tick >= 5
              let marks =
                attached
                ? V(
                  Float((edition.rawValue + k) % 7), Float((edition.rawValue + k + 3) % 7),
                  k == 1 ? -1 : 1, Float(flags + 3 + 1024))
                : V(Float(seed % 8), Float((seed + 3) % 8), 1, Float(flags))
              let cb = queue.makeCommandBuffer()!
              let r = MTLRenderPassDescriptor()
              let c = r.colorAttachments[0]!
              c.texture = texture
              c.loadAction = .clear
              c.clearColor = MTLClearColorMake(0, 0, 0, 0)
              c.storeAction = .store
              let encoder = cb.makeRenderCommandEncoder(descriptor: r)!
              let entering = elapsed < timing.y * 0.5
              let kind = entering ? marks.x : marks.y
              let edge = entering ? elapsed : elapsed - timing.y
              let connected =
                attached && timing.y >= 1.65 && kind > 0 && edge >= -0.395 && edge <= 0.485
              let fold =
                connected ? V(phrase.focus.x * 0.5, phrase.focus.y * 0.5, edge, kind) : V.zero
              let u = [
                screen, timing,
                V(Float(plan.gesture.rawValue), 0.92, 0, k == 1 ? 0 : 2),
                V(1, 0.95, 0.84, 1), V(1, 0.5, 0.28, 1), V(0.52, 0.75, 1, 1),
                V(elapsed + 9, 0.5, -1, 31),
                V(0.76, 12, 0, 0.57), phrase.focus,
                marks, fold,
              ]
              // Isolate the moving glyphs from the separate trail of light.
              if connected && !comparing {
                let passage = [
                  V(phrase.anchors.z, phrase.anchors.w, phrase.anchors.x, phrase.anchors.y),
                  V((edge + 0.395) / 0.88, kind, 1, Float(edition.rawValue)),
                ]
                encoder.setRenderPipelineState(bridge)
                encoder.setVertexBytes(passage, length: 32, index: 0)
                encoder.setVertexBytes(u, length: u.count * 16, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 130)
              }
              encoder.setRenderPipelineState(pipeline)
              encoder.setVertexBuffer(phrase.letters, offset: 0, index: 0)
              encoder.setVertexBytes(u, length: u.count * 16, index: 1)
              encoder.setFragmentBytes(u, length: u.count * 16, index: 1)
              encoder.setFragmentTexture(phrase.atlas, index: 0)
              encoder.drawPrimitives(
                type: .triangle, vertexStart: 0, vertexCount: 72, instanceCount: phrase.count)
              encoder.endEncoding()
              cb.commit()
              cb.waitUntilCompleted()
              if let error = cb.error { throw error }
              texture.getBytes(
                &bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
              frames += 1
              if comparing {
                if (tick - phases.count).isMultiple(of: 2) {
                  swap(&previous, &bytes)
                } else {
                  var difference = 0, ink = 0
                  for a in stride(from: 3, to: bytes.count, by: 4) {
                    ink += Int(previous[a])
                    difference += abs(Int(bytes[a]) - Int(previous[a]))
                  }
                  let change = Double(difference) / Double(max(ink, 1))
                  comparisons += 1
                  worstChange = max(worstChange, change)
                  if ink == 0 || change > 0.005 {
                    jumps += 1
                    if jumps < 5 { print("jump", edition, location, i, timing, change) }
                  }
                }
                continue
              }
              var closest = 1.0
              for y in 0..<h {
                for x in 0..<w where bytes[(y * w + x) * 4 + 3] > 60 {
                  closest = min(
                    closest, Double(min(x, w - 1 - x)) / Double(w),
                    Double(min(y, h - 1 - y)) / Double(h))
                }
              }
              if closest == 1 && (attached || elapsed > 1 && elapsed < 3) {
                missing += 1
                if missing < 8 { print("empty", edition, i, elapsed, marks) }
              }
              if closest < 0.04 {
                violations += 1
                if violations < 8 { print("bezel", edition, location, i, elapsed, closest) }
              }
              safe = min(safe, closest)
            }
          }
        }
      }
      print(w, h, "minimum clear edge", Int(1000 * safe) / 10, "%", safe)
    }
    print(frames, "GPU frames,", violations, "inside bezel,", missing, "missing poses")
    print(comparisons, "boundary comparisons,", jumps, "jumps, largest ink change", worstChange)
    if violations + missing + jumps > 0 { exit(1) }
  }
}
