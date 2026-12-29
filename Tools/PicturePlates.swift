// Offline, text-free stills for iOS when Metal is unavailable in the background.
// Run Tools/picture-plates.sh with a built Mac default.metallib after editing Worlds.
import AksaraKit
import AppKit
import Metal
import SwiftUI

@main struct PicturePlates {
  @MainActor static func main() throws {
    typealias V = SIMD4<Float>
    let device = MTLCreateSystemDefaultDevice()!
    let queue = device.makeCommandQueue()!
    let lib = try device.makeLibrary(URL: URL(fileURLWithPath: CommandLine.arguments[1]))
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = lib.makeFunction(name: "planeVertex")
    descriptor.fragmentFunction = lib.makeFunction(name: "environmentFragment")
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    let width = 640
    let height = 360
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    desc.usage = [.shaderRead, .renderTarget]
    desc.storageMode = .shared
    let canvas = device.makeTexture(descriptor: desc)!
    let clear = device.makeTexture(descriptor: desc)!
    let rect = MTLRegionMake2D(0, 0, width, height)
    let blank = [UInt32](repeating: 0, count: width * height)
    clear.replace(region: rect, mipmapLevel: 0, withBytes: blank, bytesPerRow: width * 4)
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = canvas
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    for pair in ScenePair.all {
      try autoreleasepool {
        let palette = StageColors(style: StageDesign(pair: pair).forWorld())
        func pigment(_ color: Color) -> V {
          let value = color.resolve(in: EnvironmentValues())
          return V(value.red, value.green, value.blue, 1)
        }
        let place = pair.world.rawValue
        let world = [
          V(16.0 / 9, 1, Float(height), 0.78), V(9.2, Float(place), 31, 0.46),
          0.58 * pigment(palette.flame) + 0.42 * pigment(palette.glint),
          pigment(palette.ice), V(0, 0, 0, 1),
        ]
        let command = queue.makeCommandBuffer()!
        let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(clear, index: 0)
        encoder.setFragmentTexture(clear, index: 1)
        encoder.setFragmentBytes(world, length: world.count * 16, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        precondition(command.status == .completed)
        let ctx = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue)!
        canvas.getBytes(ctx.data!, bytesPerRow: width * 4, from: rect, mipmapLevel: 0)
        let image = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try image.representation(using: .jpeg, properties: [.compressionFactor: 0.84])!.write(
          to: URL(fileURLWithPath: "Apps/Phone/Worlds/\(place).jpg"), options: .atomic)
      }
    }
    print("Rendered", ScenePair.all.count, "text-free World stills")
  }
}
