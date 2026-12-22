import AksaraKit
import AppKit
import Foundation
import Metal
import SwiftUI

@main struct WorldProof {
  @MainActor static func main() throws {
    typealias V = SIMD4<Float>
    let device = MTLCreateSystemDefaultDevice()!
    let queue = device.makeCommandQueue()!
    let lib = try device.makeLibrary(URL: URL(fileURLWithPath: CommandLine.arguments[1]))
    let sky = try pipeline("plane", "environment")
    let scene = try pipeline("plane", "scenery")
    let finish = try pipeline("plane", "finishStage")
    let type = try pipeline("letter", "letter")
    let score = try Importer.read("[00:00]Follow the light", duration: 6_000_000)
    let plan = Choreography(
      cue: score.cues[0], line: score.reading.lines[0], section: .verse, seed: 23)
    let w = 960
    let h = 540
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    desc.usage = [.shaderRead, .renderTarget]
    desc.storageMode = .shared
    let canvas = device.makeTexture(descriptor: desc)!
    let text = device.makeTexture(descriptor: desc)!
    let comparison = device.makeTexture(descriptor: desc)!
    let reduced = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: w / 2, height: h / 2, mipmapped: false)
    reduced.usage = [.shaderRead, .renderTarget]
    reduced.storageMode = .private
    let room = device.makeTexture(descriptor: reduced)!
    let dye = device.makeTexture(descriptor: reduced)!
    reduced.pixelFormat = .rg16Unorm
    let mapping = device.makeTexture(descriptor: reduced)!
    var peakDrift = 0.0
    let edge = V(Float(w) / Float(h), 1, Float(h), 0.78)
    func pipeline(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = lib.makeFunction(name: v + "Vertex")
      descriptor.fragmentFunction = lib.makeFunction(name: f + "Fragment")
      let color = descriptor.colorAttachments[0]!
      color.pixelFormat = .bgra8Unorm
      color.isBlendingEnabled = f == "letter"
      if f == "scenery" {
        descriptor.colorAttachments[1].pixelFormat = .bgra8Unorm
        descriptor.colorAttachments[2].pixelFormat = .rg16Unorm
      }
      color.sourceRGBBlendFactor = .one
      color.destinationRGBBlendFactor = .oneMinusSourceAlpha
      color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      return try device.makeRenderPipelineState(descriptor: descriptor)
    }
    func target(_ tex: MTLTexture, _ cmd: MTLCommandBuffer) -> MTLRenderCommandEncoder {
      let d = MTLRenderPassDescriptor()
      let c = d.colorAttachments[0]!
      c.texture = tex
      c.loadAction = .clear
      c.storeAction = .store
      c.clearColor = MTLClearColorMake(0, 0, 0, 0)
      return cmd.makeRenderCommandEncoder(descriptor: d)!
    }
    var timings = [Double]()
    for place in LyricWorld.allCases {
      try autoreleasepool {
        let pair = ScenePair.all[place.rawValue]
        let d = Typesetter(
          cue: score.cues[0], plan: plan, section: .verse, extent: CGSize(width: w, height: h),
          large: false, controls: false, mode: .world, seed: 23, edition: pair.worldPrint,
          place: place.rawValue)
        let phrase = PrintedPhrase(d, device: device)!
        let cmd = queue.makeCommandBuffer()!
        let en = target(text, cmd)
        let palette = StageColors(style: StageDesign(pair: pair).forWorld())
        func pigment(_ color: Color) -> V {
          let value = color.resolve(in: EnvironmentValues())
          return V(value.red, value.green, value.blue, 1)
        }
        let hue = 0.58 * pigment(palette.flame) + 0.42 * pigment(palette.glint)
        let blue = pigment(palette.ice)
        let u = [
          edge, V(2.7, 6, 1, 0.56), V(2, 0.8, 0, 0), V(1, 0.97, 0.91, 1), hue, blue,
          V(3, 0.3, -1, 31), V.zero, phrase.focus,
          V(3, 2, 1, Float((place.rawValue + 1) * 4096 + (phrase.stacked ? 2048 : 0))), V.zero,
        ]
        en.setRenderPipelineState(type)
        en.setVertexBuffer(phrase.letters, offset: 0, index: 0)
        en.setVertexBytes(u, length: u.count * 16, index: 1)
        en.setFragmentBytes(u, length: u.count * 16, index: 1)
        en.setFragmentTexture(phrase.atlas, index: 0)
        en.drawPrimitives(
          type: .triangle, vertexStart: 0, vertexCount: 72, instanceCount: phrase.count)
        en.endEncoding()
        let encoder = target(canvas, cmd)
        let world = [edge, V(2.7, Float(place.rawValue), 31, 0.46), hue, blue, V(0, 0, 0, 2)]
        encoder.setRenderPipelineState(sky)
        encoder.setFragmentTexture(text, index: 0)
        encoder.setFragmentTexture(text, index: 1)
        encoder.setFragmentBytes(world, length: world.count * 16, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        // Draw the very same moment through the TV pipeline with a half-size set.
        // A channel swap or a colour space conversion should fail on the source
        // pixels, before a display profile or JPEG encoding can mask the error.
        let layers = MTLRenderPassDescriptor()
        for (i, texture) in [room, dye, mapping].enumerated() {
          layers.colorAttachments[i].texture = texture
          layers.colorAttachments[i].loadAction = .dontCare
          layers.colorAttachments[i].storeAction = .store
        }
        var scaled = world
        scaled[0].z *= 0.5
        let light = cmd.makeRenderCommandEncoder(descriptor: layers)!
        light.setRenderPipelineState(scene)
        light.setFragmentTexture(text, index: 0)
        light.setFragmentTexture(text, index: 1)
        light.setFragmentBytes(scaled, length: scaled.count * 16, index: 0)
        light.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        light.endEncoding()
        let final = target(comparison, cmd)
        final.setRenderPipelineState(finish)
        for (i, texture) in [text, room, dye, mapping].enumerated() {
          final.setFragmentTexture(texture, index: i)
        }
        final.setFragmentBytes(scaled, length: scaled.count * 16, index: 0)
        final.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        final.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        precondition(cmd.status == .completed)
        timings.append((cmd.gpuEndTime - cmd.gpuStartTime) * 1000)
        let ctx = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue)!
        canvas.getBytes(
          ctx.data!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let original = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var sampled = [UInt8](repeating: 0, count: w * h * 4)
        comparison.getBytes(
          &sampled, bytesPerRow: w * 4,
          from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var sums = SIMD4<Int>(repeating: 0)
        for i in stride(from: 0, to: sampled.count, by: 4) {
          for channel in 0..<3 {
            sums[channel] += Int(original[i + channel]) - Int(sampled[i + channel])
          }
        }
        let drift = Double(max(abs(sums.min()), abs(sums.max()))) / Double(w * h)
        peakDrift = max(peakDrift, drift)
        precondition(drift < 6, "Mean channel drift in \(place) is \(drift) out of 255")
        let image = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try image.representation(using: .jpeg, properties: [.compressionFactor: 0.93])!.write(
          to: URL(fileURLWithPath: String(format: ".artifacts/worlds/%02d.jpg", place.rawValue)))
      }
    }
    print("Maximum mean channel drift across Worlds", peakDrift, "out of 255")
    print(
      "Paired Metal draws", timings.count, "median ms", timings.sorted()[timings.count / 2],
      "max ms",
      timings.max()!)
  }
}
