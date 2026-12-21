import AVFoundation
import AksaraKit
import Foundation

struct Track: Sendable {
  let url: URL
  let sidecar: URL?
  var title: String { url.deletingPathExtension().lastPathComponent }
  struct Loaded: Sendable {
    let duration: Micros
    let score: Score?
    let raw, format: String
  }

  @concurrent static func scan(_ folder: URL) async throws -> [Track] {
    let files = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
      options: .skipsHiddenFiles
    ).filter {
      guard let v = try? $0.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
        return false
      }
      return v.isRegularFile == true && v.isSymbolicLink == false
    }
    let stems = Dictionary(grouping: files) { $0.deletingPathExtension().lastPathComponent }
    let audio = ["mp3", "wav", "aif", "aiff", "flac", "m4a", "aac", "caf"]
    var result = [Track]()
    for (name, group) in stems {
      let recordings = group.filter { audio.contains($0.pathExtension.lowercased()) }
      var lyrics = group.filter {
        ["lrc", "ttml", "yml", "yaml"].contains($0.pathExtension.lowercased())
      }
      lyrics += (stems[name + ".lyricsfile"] ?? []).filter { $0.pathExtension == "yaml" }
      for url in recordings {
        result.append(
          Track(url: url, sidecar: lyrics.count == 1 && recordings.count == 1 ? lyrics[0] : nil))
      }
    }
    let order = ["moon", "signal", "pulang"]
    let kit = order.allSatisfy { stems[$0] != nil }
    return result.sorted {
      if kit {
        let i = order.firstIndex(of: $0.title) ?? 3
        let j = order.firstIndex(of: $1.title) ?? 3
        if i != j { return i < j }
      }
      return $0.title.localizedStandardCompare($1.title) == .orderedAscending
    }
  }

  @concurrent func load() async throws -> Loaded {
    let asset = AVURLAsset(url: url)
    let time = try await asset.load(.duration)
    guard try await asset.load(.isPlayable), time.isNumeric, time.seconds > 0, time.seconds <= 86400
    else { throw FormatError.invalid }
    let duration = time.convertScale(1_000_000, method: .roundHalfAwayFromZero).value
    var raw = ""
    var format = "lrc"
    if let sidecar {
      format = sidecar.pathExtension.lowercased()
      if let handle = try? FileHandle(forReadingFrom: sidecar) {
        defer { try? handle.close() }
        if let data = try? handle.read(upToCount: 1_048_577), data.count <= 1_048_576 {
          raw = String(data: data, encoding: .utf8) ?? ""
        }
      }
    } else if let lyrics = try? await asset.load(.lyrics), lyrics.utf8.count <= 1_048_576 {
      raw = lyrics
    }
    if format == "lrc", let metadata = try? await asset.load(.commonMetadata) {
      for (key, tag) in [(AVMetadataKey.commonKeyArtist, "ar"), (.commonKeyTitle, "ti")] {
        guard
          let item = AVMetadataItem.metadataItems(from: metadata, withKey: key, keySpace: .common)
            .first,
          let value = try? await item.load(.stringValue)
        else { continue }
        for line in raw.split(whereSeparator: \.isNewline)
        where line.lowercased().hasPrefix("[\(tag):") && line.hasSuffix("]") {
          let tagValue = String(line.dropFirst(4).dropLast())
          if !tagValue.isEmpty && Recording.key(tagValue) != Recording.key(value) { raw = "" }
        }
      }
    }
    let score = try? Importer.read(raw, format: format, duration: duration)
    guard let score, !score.cues.isEmpty else {
      return Loaded(duration: duration, score: nil, raw: "", format: "lrc")
    }
    return Loaded(duration: duration, score: score, raw: raw, format: format)
  }
}
