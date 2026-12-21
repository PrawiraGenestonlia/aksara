import AksaraKit
import Foundation

@main struct FolderCheck {
  static func main() async throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let samples = root.appendingPathComponent("Samples")
    let items = try await Track.scan(samples)
    guard items.count == 3 else { throw FormatError.invalid }
    let temporary = root.appendingPathComponent(".artifacts/import-" + UUID().uuidString)
    let files = FileManager.default
    try files.createDirectory(at: temporary, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: temporary) }
    var durations = [Double]()
    for (index, track) in items.enumerated() {
      let name = ["moon", "signal", "pulang"][index]
      try files.copyItem(at: track.url, to: temporary.appendingPathComponent(name + ".wav"))
      guard let lyrics = track.sidecar else { throw FormatError.invalid }
      try files.copyItem(at: lyrics, to: temporary.appendingPathComponent(name + ".lrc"))
    }
    try Data([0, 1, 2]).write(to: temporary.appendingPathComponent("broken.mp3"))
    try files.createSymbolicLink(
      at: temporary.appendingPathComponent("alias.wav"), withDestinationURL: items[0].url)
    let scanned = try await Track.scan(temporary)
    guard scanned.map(\.title) == ["moon", "signal", "pulang", "broken"] else {
      throw FormatError.invalid
    }
    for i in 0..<30 {
      let before = ContinuousClock.now
      let loaded = try await scanned[i % 3].load()
      let t = before.duration(to: .now).components
      durations.append(Double(t.seconds) * 1000 + Double(t.attoseconds) / 1e15)
      guard loaded.score?.family == [Family.tide, .folds, .halo][i % 3] else {
        throw FormatError.invalid
      }
    }
    guard (try? await scanned[3].load()) == nil else { throw FormatError.invalid }
    print(
      "Renamed sidecars matched. Explicit demo order, symlink exclusion and corrupt audio rejection passed."
    )
    print("30 AVAsset + score loads, warm p95 (ms):", durations.dropFirst(3).sorted()[25])
  }
}
