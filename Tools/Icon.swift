import AppKit
import SwiftUI

@main struct Icon {
  @MainActor static func main() throws {
    let directory = URL(filePath: ".artifacts/Aksara.iconset")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let phoneArt = BrandBase().overlay { AksaraMark().padding(148) }.frame(
      width: 1024, height: 1024)
    let phone = ImageRenderer(content: phoneArt)
    phone.isOpaque = true
    try NSBitmapImageRep(cgImage: phone.cgImage!).representation(using: .png, properties: [:])!
      .write(to: URL(filePath: "Apps/Phone/Assets.xcassets/AppIcon.appiconset/Aksara.png"))
    let rim = RoundedRectangle(cornerRadius: 186, style: .continuous)
    let mac = BrandBase().overlay { AksaraMark().padding(110) }
      .clipShape(rim).overlay(rim.strokeBorder(.white.opacity(0.2), lineWidth: 3))
      .frame(width: 824, height: 824).shadow(color: .black.opacity(0.32), radius: 21, y: 16)
      .frame(width: 1024, height: 1024)
    let renderer = ImageRenderer(content: mac)
    for base in [16, 32, 128, 256, 512] {
      for factor in [1, 2] {
        renderer.scale = Double(base * factor) / 1024
        let suffix = factor == 1 ? "" : "@2x"
        let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(
          using: .png, properties: [:])!
        try png.write(to: directory.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
      }
    }
  }
}
