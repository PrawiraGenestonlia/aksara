import AksaraKit
import AppKit
import SwiftUI

@main struct ArtProof {
  @MainActor static func main() throws {
    let root = URL(filePath: "Docs/Proof/Scenes", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let samples = try Importer.read(
      "[00:00.00]The streets are silver\n[00:05.00]月光落在海面上\n[00:10.00]The quiet of an empty street in the middle of September\n[00:14.00]遠方  月光落在海面上",
      duration: 19_000_000)
    let all = Edition.allCases
    precondition(all.count == 65 && Set(all.map(\.plate.name)).count == all.count)
    var book = SceneBook()
    book.rate(.sea, favorite: true)
    book.rate(.aurora, favorite: true)
    book.active = "♥"
    precondition(book.pool == [Edition.sea.rawValue, Edition.aurora.rawValue])
    book = SceneBook(book.json)
    var probe = StageDesign(seed: 827)
    probe.select(samples.reading, avoiding: [], book: book, remix: 1, skip: Edition.sea.rawValue)
    precondition(probe.edition == .aurora)
    book.rate(.aurora, favorite: false)
    probe.select(samples.reading, avoiding: [], book: book, remix: 2, skip: Edition.sea.rawValue)
    precondition(probe.edition == .sea && book.excluded.contains(Edition.aurora.rawValue))
    book.groups["Evening"] = [Edition.solstice.rawValue, Edition.mountain.rawValue]
    book.active = "Evening"
    precondition(SceneBook(book.json).pool.count == 2)
    var baseline = 0
    var learned = 0
    let neutral = SceneBook()
    var trained = SceneBook()
    trained.rate(.sea, favorite: true)
    for seed in 0..<1600 {
      var style = StageDesign(seed: seed * 139)
      style.select(samples.reading, avoiding: [], book: neutral)
      if style.edition == .sea { baseline += 1 }
      style.select(samples.reading, avoiding: [], book: trained)
      if style.edition == .sea { learned += 1 }
    }
    precondition(learned > baseline)
    print("Favorite choice rate before and after learning", baseline, learned, "of 1600")
    var history = [Int]()
    for seed in 1...2000 {
      var style = StageDesign(seed: seed * 319)
      style.select(samples.reading, avoiding: Array(history.suffix(14)))
      precondition(!history.suffix(14).contains(style.edition.rawValue))
      history.append(style.edition.rawValue)
    }
    print(
      "2000 consecutive choices, zero repeats within 14. Reached", Set(history).count,
      "scenes for a single score.")
    var varied = Set<Edition>()
    let tracks = try ["rain", "flight", "night", "city", "quiet", "fire", "forest", "love", "lost"]
      .enumerated().map { i, word in
        try Importer.read(
          "[00:00.00]" + word + " in the distance", duration: Micros(1_000_000 + i * 700_000))
      }
    for i in 0..<3000 {
      var style = StageDesign(seed: (i * 7481) % 16_777_213)
      style.titleMood = SongReading.Mood.allCases[(i / 9) % 9]
      style.contrast = Double((i * 121) % 100) / 100
      style.select(tracks[i % 9].reading, avoiding: Array(history.suffix(14)))
      varied.insert(style.edition)
      history.append(style.edition.rawValue)
    }
    print("Varied timing, imagery and cover contrast reached", varied.count, "scenes.")
    precondition(varied == Set(ScenePair.all.filter { $0.world.automatic }.map(\.gallery)))
    var stills = Set<Data>()
    var html = ""
    for scene in all {
      let id = scene.rawValue
      let index = String(format: "%02d", id)
      let style = StageDesign(pair: .primary(scene))
      // Isolate the art from text transitions, grain, breath and view animations.
      let frames = try [1.5, 5.4].map { time -> Data in
        let field = ChromaticField(
          design: style, time: time, inks: StageColors(style: style), breath: 0)
        guard let frame = ImageRenderer(content: field.frame(width: 256, height: 144)).cgImage,
          let bytes = frame.dataProvider?.data
        else { throw FormatError.invalid }
        return bytes as Data
      }
      precondition(frames[0] != frames[1], "Static background " + scene.plate.name)
      precondition(stills.insert(frames[0]).inserted, "Duplicate background " + scene.plate.name)
      if id == 54 { html += "<h2>New prints</h2>" }
      if id < 54 && id % 6 == 0 { html += "<h2>" + Edition.groups[scene.group] + "</h2>" }
      html +=
        "<button><img src='\(index).jpg' alt=''><span>\(String(format:"%02d",id+1)) &nbsp; \(scene.plate.name)</span></button>\n"
      var prior: Data?
      for (suffix, width, height, time) in [
        ("", 960, 540, 2_400_000), ("han", 360, 780, 7_000_000), ("long", 480, 270, 12_000_000),
        ("midnight", 480, 270, 2_400_000),
        ("next", 960, 540, 3_600_000), ("pair", 720, 405, 16_000_000),
      ] {
        try autoreleasepool {
          let stage = Stage(
            score: samples, time: Micros(time), design: style,
            overrideMode: suffix == "midnight"
              ? .midnight : .gallery
          ).frame(
            width: CGFloat(width), height: CGFloat(height))
          let renderer = ImageRenderer(content: stage)
          guard let frame = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: frame).representation(
              using: .jpeg, properties: [.compressionFactor: 0.93])
          else { throw FormatError.invalid }
          if suffix.isEmpty { prior = data }
          if suffix == "next" {
            precondition(prior != data)
            return
          }
          let output =
            suffix.isEmpty
            ? root.appendingPathComponent(index + ".jpg")
            : URL(filePath: ".artifacts/" + suffix + index + ".jpg")
          try data.write(to: output)
        }
      }
    }
    print(stills.count, "distinct backgrounds animated without typography or breath.")
    let layout = try String(contentsOf: URL(filePath: "Tools/gallery.html"), encoding: .utf8)
    try layout.replacingOccurrences(of: "<!-- SCENES -->", with: html).write(
      to: root.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
  }
}
