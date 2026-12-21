import AksaraKit
import CoreText
import SwiftUI

@main struct StageProof {
  @MainActor static func main() throws {
    let movie = CommandLine.arguments.contains("--video")
    for (i, name) in ["01 - After Rain", "02 - Paper Birds", "03 - Senja"].enumerated() {
      let source = try String(contentsOf: URL(filePath: "Samples/\(name).lrc"), encoding: .utf8)
      let score = try Importer.read(source, duration: [40_000_000, 24_000_000, 26_000_000][i])
      var design = StageDesign(seed: [0, 2, 13][i])
      design.edition = [Edition.sea, .folds, .silk][i]
      design.pace = score.reading.pace
      design.hues = [[248, 352, 29], [349, 35, 195], [162, 225, 303]][i]
      let frames: [Micros] =
        i == 0
        ? [700000, 2_000_000, 4_100_000, 5_312_500, 5_540_000, 6_500_000, 11_000_000, 30_900_000]
        : [3_000_000, 7_000_000]
      if movie {
        let clips = [[(0, 14)], [(0, 8)], [(0, 10)]]
        for (start, seconds) in clips[i] {
          for frame in 0..<(seconds * 30) {
            let time = Micros(start) * 1_000_000 + Micros(frame) * 1_000_000 / 30
            try autoreleasepool {
              let image = ImageRenderer(
                content: Stage(score: score, time: time, design: design).frame(
                  width: 1280, height: 720))
              guard let cg = image.cgImage,
                let data = NSBitmapImageRep(cgImage: cg).representation(
                  using: .jpeg, properties: [.compressionFactor: 0.96])
              else { throw FormatError.invalid }
              FileHandle.standardOutput.write(data)
            }
          }
        }
        continue
      }
      for time in frames {
        let image = ImageRenderer(
          content: Stage(score: score, time: time, design: design).frame(width: 1920, height: 1080))
        guard let cg = image.cgImage,
          let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else { throw FormatError.invalid }
        try png.write(to: URL(filePath: ".artifacts/Stage-\(i)-\(time).png"))
      }
    }
  }
}
