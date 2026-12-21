import AksaraKit
import CoreGraphics
import Foundation
import ImageIO

/// Local color quantization. Only RGB measurements leave this cover sampler.
enum CoverDirection {
  static func sample(_ source: Data) -> ([Int], Double) {
    let side = 32
    var rgba = [UInt8](repeating: 0, count: side * side * 4)
    guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB), source.count < 8_388_608,
      let ref = CGImageSourceCreateWithData(source as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        ref, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    else { return ([], 0.5) }
    rgba.withUnsafeMutableBytes { ptr in
      let ctx = CGContext(
        data: ptr.baseAddress, width: side, height: side, bitsPerComponent: 8,
        bytesPerRow: side * 4, space: sRGB,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
          | CGImageAlphaInfo.premultipliedLast.rawValue)
      ctx?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    var bins = [Double](repeating: 0, count: 36)
    var sum = 0.0
    var square = 0.0
    for i in stride(from: 0, to: rgba.count, by: 4) {
      let r = Double(rgba[i]) / 255
      let g = Double(rgba[i + 1]) / 255
      let b = Double(rgba[i + 2]) / 255
      let value = max(r, g, b)
      let delta = value - min(r, g, b)
      let light = r * 0.3 + g * 0.59 + b * 0.11
      sum += light
      square += light * light
      guard delta > 0.065, value > 0.1 else { continue }
      let raw =
        value == r ? (g - b) / delta : value == g ? (b - r) / delta + 2 : (r - g) / delta + 4
      let bin = Int((raw * 6).rounded() + 36) % 36
      bins[bin] += delta * delta + 0.08
    }
    var hues: [Int] = []
    for i in bins.indices.sorted(by: { bins[$0] > bins[$1] }) where bins[i] > 0.6 {
      let hue = i * 10
      if hues.allSatisfy({ min(abs($0 - hue), 360 - abs($0 - hue)) >= 40 }) { hues.append(hue) }
      if hues.count == 3 { break }
    }
    let n = Double(side * side)
    return (hues, min(1, sqrt(max(0, square / n - pow(sum / n, 2))) * 3.8))
  }

  static func read(_ url: URL) async throws -> ([Int], Double) {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 10
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    try Task.checkCancellation()
    return sample(data)
  }
}
