import AppKit
import SwiftUI

@main struct TVIcon {
  @MainActor static func main() throws {
    let root = URL(filePath: "Apps/TV/Assets.xcassets")
    func catalog(_ url: URL, _ values: [String: Any]) throws {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      let json = values.merging(["info": ["version": 1, "author": "xcode"]]) { $1 }
      try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        .write(to: url.appendingPathComponent("Contents.json"))
    }
    try catalog(root, [:])
    let brand = root.appendingPathComponent("AksaraTV.brandassets")
    var assets: [[String: String]] = []
    for (name, w, h, role) in [
      ("Small", 400, 240, "primary-app-icon"), ("Large", 1280, 768, "primary-app-icon"),
      ("Shelf", 1920, 720, "top-shelf-image"), ("Wide", 2320, 720, "top-shelf-image-wide"),
    ] {
      let icon = role == "primary-app-icon"
      let path = name + (icon ? ".imagestack" : ".imageset")
      let url = brand.appendingPathComponent(path)
      assets.append(["filename": path, "idiom": "tv", "role": role, "size": "\(w)x\(h)"])
      let layers = ["Type", "Sky"]
      if icon { try catalog(url, ["layers": layers.map { ["filename": $0 + ".imagestacklayer"] }]) }
      for layer in (icon ? layers : ["Poster"]) {
        var output = url
        if icon {
          output = url.appendingPathComponent(layer + ".imagestacklayer")
          try catalog(output, [:])
          output = output.appendingPathComponent("Content.imageset")
        }
        let factors = name == "Large" ? [1] : [1, 2]
        try catalog(
          output,
          ["images": factors.map { ["filename": "\($0).png", "idiom": "tv", "scale": "\($0)x"] }])
        for factor in factors {
          let content = ZStack {
            if icon {
              if layer == "Sky" { BrandBase() }
              if layer == "Type" {
                AksaraMark().frame(width: Double(h) * 0.78, height: Double(h) * 0.78)
              }
            } else {
              Image(nsImage: NSImage(contentsOfFile: "Apps/Art.xcassets/Veil.imageset/Veil.png")!)
                .resizable().scaledToFill()
                .frame(width: CGFloat(w), height: CGFloat(h)).clipped()
              HStack(spacing: 36) {
                AksaraMark().frame(width: 245, height: 245)
                Spacer()
              }.padding(.leading, CGFloat(w) * 0.13)
            }
          }.frame(width: CGFloat(w), height: CGFloat(h)).clipped()
          let renderer = ImageRenderer(content: content)
          renderer.scale = CGFloat(factor)
          renderer.isOpaque = layer != "Type"
          let data = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(
            using: .png, properties: [:])!
          try data.write(to: output.appendingPathComponent("\(factor).png"))
        }
      }
    }
    try catalog(brand, ["assets": assets])
  }
}
