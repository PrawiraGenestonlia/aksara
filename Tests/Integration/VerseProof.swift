import AksaraKit
import Foundation
import ImageIO
import Metal

#if canImport(FoundationModels)
  import FoundationModels
#endif

@main struct VerseProof {
  @MainActor static func main() async throws {
    // Sample a known mint card through ImageIO to catch byte order and
    // component mixups independently of the model and the Metal display.
    let card = CGContext(
      data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    card.setFillColor(red: 0.66, green: 1, blue: 0.83, alpha: 1)
    card.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, card.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
    precondition(CoverDirection.sample(data as Data).0 == [150])
    let device = MTLCreateSystemDefaultDevice()!
    let path = URL(fileURLWithPath: "Apps/Language")
    let index = LocalDirection(directory: path)
    let valid = try await index.checkSceneIndex(
      rebuild: CommandLine.arguments.contains("--build-index"))
    precondition(
      valid, "Run bash Tools/verse-proof.sh --build-index after changing a reference caption")
    print("Bundled mood and scene index agrees with fresh local inference")
    let director = LocalDirection(directory: path)
    // The same track runs through the real player on the phone and TV simulators.
    let follow = try Importer.read(
      "[00:00.00]A ripple on the water\n[00:06.00]Fold the moon into the tide\n[00:12.00]The last boat slips away\n[00:20.00]Lanterns drift across the bay\n[00:32.00]Carry the light\n[00:46.00]Follow the current",
      duration: 120_000_000)
    let matched = try await director.read(follow)!
    let opening = StageDesign(
      song: Recording(
        id: "afterRain", title: "After Rain", artist: "Still Water", duration: 120_000_000))
    let placeholder = opening.playback(reading: nil, local: nil, displayed: nil, revealed: false)
    let final = opening.playback(
      reading: follow.reading, local: matched, displayed: placeholder, revealed: true)
    precondition(final.pair.world.name == "Midnight Harbour" && final.pair != placeholder.pair)
    print("Follow before", placeholder.pair.title, "resolved", final.pair.title)
    let study = [
      "The moon watches over us\nA thousand stars come out tonight\nWe dream beneath the dark sky",
      "I miss you more each day\nThe house is empty since you went away\nI feel so sad and alone",
      "I am happy you are home\nI love you now and always\nWe are finally together",
      "I watch the breakers roll in\nFoam is rushing across the shore\nA boat and its anchor below",
      "遠方  月光落在海面上\n雨過天青\n一葉輕舟",
      "A short silence\nEcho-echo-echo-echo-echo\nOne more line with an unexpectedly complicated long phrase to measure",
    ]
    let legacy: [Int: Edition] = [
      8: .tower, 23: .fire, 44: .sound, 45: .frond, 47: .tide, 58: .balance,
    ]
    for pair in ScenePair.all {
      let design = StageDesign(pair: pair)
      precondition(design.edition == pair.gallery)
      precondition(design.forWorld().edition == (legacy[pair.id] ?? pair.gallery))
      precondition(design.forWorld().pair == design.pair)
    }
    precondition(ScenePair.all.count == 65 && Edition.allCases.count == 65)
    precondition(Set(ScenePair.all.map(\.gallery)) == Set(Edition.allCases))
    precondition(ScenePair.all.map(\.world) == LyricWorld.allCases)
    for scene in Edition.allCases {
      let pair = ScenePair.primary(scene)
      precondition(pair.gallery == scene)
      precondition(ScenePair.pinned(pair.id) == pair)
    }
    precondition(ScenePair.pinned(-1) == nil && ScenePair.pinned(65) == nil)
    for pair in ScenePair.all {
      precondition(ScenePair.pinned(pair.id) == pair)
      var b = SceneBook()
      b.active = "Only"
      b.groups["Only"] = [pair.gallery.rawValue]
      var style = StageDesign(seed: 371)
      style.select(nil, avoiding: [], book: b)
      precondition(style.pair == pair && style.edition == pair.gallery)
    }
    print("65 Gallery plates, 65 world links, 65 pin round trips and collection filters verified")
    // Reproduce both Spotify paths. The desktop app provides the same ID,
    // a single credits string, a rounded duration and no cover. The signed-in
    // path has individual artists and artwork that may arrive in either order.
    var parity = 0
    var distinct = Set<Int>()
    var total = 0
    var subjects = Set<SongReading.Mood>()
    var runs = [ArtReading]()
    for (i, rows) in study.enumerated() {
      let source = rows.split(separator: "\n").enumerated().map {
        "[00:0\($0.offset*4)]\($0.element)"
      }.joined(separator: "\n")
      let score = try Importer.read(source, duration: 12_380_000)
      let start = Date()
      let result = try await director.read(score)!
      runs.append(result)
      let desktopScore = try Importer.read(source, duration: 12_000_000)
      let desktopResult = try await director.read(desktopScore)!
      for song in 0..<80 {
        let id = "fixture" + String(song * 179 + i)
        let mac = StageDesign(
          song: Recording(
            id: id, title: "Tide", artist: "Blue, Gold", album: "Dawn", duration: 12_000_000))
        var web = StageDesign(
          song: Recording(
            id: id, title: "Tide", artist: "Blue", album: "Dawn", duration: 12_380_000))
        let intro = mac.playback(reading: nil, local: nil, displayed: nil, revealed: false)
        web.hues = [10, 190, 271]
        web.contrast = Double(song % 2)
        let signed = web.playback(
          reading: score.reading, local: result, displayed: nil, revealed: false)
        let desktop = mac.playback(
          reading: desktopScore.reading, local: desktopResult, displayed: intro, revealed: true)
        precondition(signed.pair == desktop.pair && signed.pace == desktop.pace)
        precondition(signed.forWorld().pair == desktop.forWorld().pair)
        precondition(
          web.playback(reading: nil, local: nil, displayed: nil, revealed: false).pair == intro.pair
        )
        var refined = result
        refined.theme = .city
        refined.sentiment = -0.89
        refined.group = 8
        refined.source = "Optional refinement"
        let updated = web.playback(
          reading: score.reading, local: refined, displayed: signed, revealed: true)
        precondition(updated.pair == signed.pair && updated.hues == signed.hues)
        precondition(updated.analysis?.theme == .city)
        distinct.insert(desktop.pair.id)
        if intro.pair != desktop.pair { parity += 1 }
      }
      if i < 4 { precondition(result.source.contains("MiniLM")) }
      var style = StageDesign(seed: 27)
      style.interpret(result)
      style.select(score.reading, avoiding: [])
      subjects.insert(result.theme)
      print(
        "Study", i, result.source, result.theme, result.sentiment, style.pair.title,
        style.hues, Date().timeIntervalSince(start))
      if i == 0 {
        if let f = await director.refine(score, base: result) {
          print("On-device generation verified", f.source, f.theme, f.hues, f.energy)
          precondition(
            f.hues == result.hues && f.hues.count == 3
              && f.hues.allSatisfy { (0...359).contains($0) })
        } else {
          print("No system response, using local encoder")
        }
      }
      for j in score.cues.indices {
        for edge in [
          CGSize(width: 1920, height: 1080), CGSize(width: 393, height: 852),
          CGSize(width: 820, height: 540),
        ] {
          for seed in 0..<6 {
            let plate = Edition.allCases[(i * 18 + j * 6 + seed) % Edition.allCases.count]
            let cue = score.cues[j]
            let plan = Choreography(
              cue: cue, line: score.reading.lines[j], section: score.journey.lines[j], seed: seed)
            let d = Typesetter(
              cue: cue, plan: plan, section: score.journey.lines[j], extent: edge,
              large: seed % 2 == 0, controls: seed % 3 == 1, mode: .gallery, seed: seed,
              edition: plate,
              accent: seed % 3 == 0 ? .statement : seed % 3 == 1 ? .plain : .returnPhrase)
            let pieces = d.layout()
            precondition(!pieces.isEmpty)
            let extent = pieces.reduce(CGRect.null) { $0.union($1.rect) }
            let unit = min(edge.width, edge.height)
            precondition(max(abs(extent.minX), abs(extent.maxX)) < edge.width / unit * 0.46)
            precondition(max(abs(extent.minY), abs(extent.maxY)) < edge.height / unit * 0.40)
            let image = PrintedPhrase(d, device: device)!
            precondition(image.count == pieces.count && image.dust.length == 16384 * 16)
            total += 1
          }
        }
      }
    }
    precondition(subjects.count >= 4 && runs[1].sentiment < runs[2].sentiment)
    // A fast tap can reveal an untinted print before cover extraction or
    // the optional language model returns. Exercise the real palette merge.
    var paintChecks = 0
    for pair in ScenePair.all {
      for source in [[Int](), [177], [180, 92, 14]] {
        for refinement in [[Int](), [21], [12, 201, 46]] {
          var shown = StageDesign(pair: pair)
          shown.hues = source
          shown.contrast = 0.81
          let before = StageColors(style: shown)
          var reading = runs[0]
          reading.hues = refinement
          var incoming = StageDesign(seed: 49)
          incoming.interpret(reading)
          _ = StageColors(style: incoming)
          incoming.preserveSet(shown, lighting: true)
          let after = StageColors(style: incoming)
          precondition(
            incoming.contrast == shown.contrast && before.ground == after.ground
              && before.flame == after.flame
              && before.core == after.core && before.ice == after.ice && before.glint == after.glint
          )
          precondition(
            incoming.analysis?.identity == reading.identity && incoming.pair.id == pair.id)
          paintChecks += 1
        }
      }
    }
    print(paintChecks, "late palette updates preserve the lighting")
    let syllables = try Importer.read("[00:00]燈漸熄 人漸遠 風漸輕 城市入夢 列車抵站", duration: 7_000_000)
    let cue = syllables.cues[0]
    let verse = Choreography(cue: cue, line: syllables.reading.lines[0], section: .verse, seed: 13)
    let boundaries = Set([0, 3, 6, 9, 13])
    for size in [
      CGSize(width: 390, height: 844), CGSize(width: 780, height: 949),
      CGSize(width: 1920, height: 1080),
    ] {
      for plate in Edition.allCases {
        let design = Typesetter(
          cue: cue, plan: verse, section: .verse, extent: size, large: false, controls: false,
          mode: .world, seed: 13, edition: plate)
        let layout = design.layout()
        precondition(layout.count == 17)
        let starts = Set(
          layout.indices.filter { i in i == 0 || abs(layout[i].y - layout[i - 1].y) > 0.01 })
        precondition(
          starts.isSubset(of: boundaries) && starts.count == 3, "split phrase at \(starts)")
      }
    }
    print("162 spaced Han compositions keep original groups")
    let calls = try Importer.read(
      "[00:00]between your hands\n[00:04]between your hands\n[00:08]Langit pulang (angin malam)",
      duration: 12_000_000)
    var checks = 0
    for size in [CGSize(width: 390, height: 844), CGSize(width: 1920, height: 1080)] {
      for pair in ScenePair.all {
        for i in calls.cues.indices {
          let cue = calls.cues[i]
          let p = Choreography(
            cue: cue, line: calls.reading.lines[i], section: .chorus, seed: pair.id)
          let d = Typesetter(
            cue: cue, plan: p, section: .chorus, extent: size,
            large: false, controls: false, mode: .world, seed: pair.id, edition: pair.worldPrint,
            accent: calls.journey.accents[i], place: pair.id)
          let layout = d.layout()
          precondition(!layout.isEmpty)
          if i < 2 {
            // A possessive does not deserve a row of its own.
            let rows = Set(layout.map { $0.phrase.z })
            precondition(rows.count <= 2, "Orphaned modifier")
          } else {
            let reply = layout.filter { $0.rhythm.y > 0.5 }
            precondition(reply.allSatisfy { $0.rhythm.z < 1 })
            precondition(Set(reply.map { $0.phrase.z }).count == 1, "Split backing response")
          }
          checks += 1
        }
      }
    }
    print(checks, "lead and backing vocal layouts checked")
    let readings = [
      ("街角還留著你的影子", "遺失的時光再也回不去", "沒有你只剩下回憶", false),
      ("那些年你说过永远", "想念你的笑容", "曾经的温暖回不去", false),
      ("今晚燈籠都亮了", "我們一起歡笑", "慶祝重逢的快樂", true),
      ("Jalan ini terasa sepi", "Aku masih rindu", "Hilang tanpamu", false),
      ("Bahagia bersamamu", "Kita tertawa bersama", "Dalam pelukanmu", true),
      ("もう会えない", "さよならのあと", "涙に消えた", false),
      ("보고 싶어", "이별 뒤의 밤", "눈물과 추억", false),
    ]
    for (a, b, c, warm) in readings {
      let story = try Importer.read(
        "[00:00]" + a + "\n[00:04]" + b + "\n[00:08]" + c, duration: 12_000_000)
      let local = try await director.read(story)!
      var design = StageDesign(seed: 2907)
      design.interpret(local)
      design.select(story.reading, avoiding: [])
      var picks = Set<Int>()
      var errors = 0
      var recent = [Int]()
      for j in 1...100 {
        var variant = StageDesign(seed: (j * 7919) % 16_777_213)
        variant.interpret(local)
        variant.select(story.reading, avoiding: Array(recent.suffix(6)))
        recent.append(variant.edition.rawValue)
        picks.insert(variant.pair.id)
        if warm ? variant.pair.valence < -0.1 : variant.pair.valence > 0.1 { errors += 1 }
      }
      print(
        "Local study", local.source, local.theme, local.sentiment, design.pair.title, "unique",
        picks.count, "conflicts", errors)
      precondition(picks.count >= 7 && errors <= 3)
      precondition(local.source.contains("MiniLM"))
      precondition(warm ? local.sentiment > 0.11 : local.sentiment < -0.11)
      precondition(warm ? design.pair.valence >= 0 : design.pair.valence <= 0.1)
    }
    print(
      "480 desktop and signed-in pairs matched,", parity, "late corrections,", distinct.count,
      "different Worlds")
    precondition(parity > 0 && distinct.count >= 8)
    let settings: [(String, Set<Int>)] = [
      ("Our city is a wasteland|Dystopia in flames|A ruined wasteland", [8]),
      ("The undead rise|Zombies take over|Run from the undead", [23]),
      ("Rewind the film|Our old movie is over|I miss you in the cinema", [60]),
      ("Under the cathedral arches|I whisper a prayer|The chapel is silent", [61]),
      ("In the orchard|A harvest of apples|A new day in the orchard", [62]),
      ("Out on the freeway|Headlights race by|I drive down the highway", [63]),
      ("Fireworks over the bay|Confetti in the sky|Fireworks for our celebration", [64]),
      ("我想念你在月台的背影|火車已經走遠|末班車帶走回憶", [7, 50, 11]),
      ("點起燈籠|慶祝我們的團圓|元宵的燈火", [9]),
      ("雨滴打在玻璃|下雨的晚上|我還是想念你", [48, 7, 50]),
      ("Menunggu kereta pulang|Berdiri di stasiun|Aku masih rindu", [7, 50, 11]),
      ("The theatre is quiet|I stand behind the curtain|The curtains rise for me", [20, 18]),
      ("An old photograph|My pictures of you|I miss you by the pier", [4, 52]),
      ("Beneath the moon|Moonlight in the harbour|Watching boats go by", [1, 24, 17, 5]),
    ]
    var aligned = 0
    for (lines, expected) in settings {
      let text = lines.split(separator: "|").enumerated().map {
        "[00:0\($0.offset*4)]\($0.element)"
      }.joined(separator: "\n")
      let score = try Importer.read(text, duration: 12_000_000)
      let local = try await director.read(score)!
      var choices = Set<Int>()
      for seed in 1...40 {
        let design = StageDesign(seed: seed * 631).playback(
          reading: score.reading, local: local, displayed: nil, revealed: false)
        choices.insert(design.pair.id)
        if expected.contains(design.pair.id) { aligned += 1 }
      }
      print("Setting", local.theme, choices.sorted(), "expected", expected.sorted())
    }
    print("Setting candidates", aligned, "of", settings.count * 40)
    precondition(aligned >= settings.count * 38)
    let chorus = try Importer.read(
      """
      [00:00]They asked me if I regretted it
      [00:02]No
      [00:04]We dance in the sun, you are my joy
      [00:06]I love you more than ever
      [00:08]A train carries us along
      [00:10]We dance in the sun, you are my joy
      [00:12]I love you more than ever
      """, duration: 14_000_000)
    let hook = try await director.read(chorus)!
    let refined = await director.refine(chorus, base: hook)
    print(
      "Refrain", hook.theme, hook.sentiment, (refined ?? hook).theme, (refined ?? hook).sentiment)
    precondition(hook.sentiment > 0)
    var sample = runs[1]
    sample.theme = .water
    sample.similarity = []
    sample.group = 1
    sample.energy = 0.3
    let warm = ScenePair.all[0]
    let cold = ScenePair.all[3]
    sample.sentiment = -0.7
    precondition(cold.affinity(sample) > warm.affinity(sample))
    sample.sentiment = 0.7
    precondition(cold.affinity(sample) < warm.affinity(sample))
    var history = [Int]()
    var matches = Set<Int>()
    var previousWorldGroup: Int?
    for i in 1...3000 {
      var style = StageDesign(seed: i * 7219 % 16_777_213)
      style.titleMood = SongReading.Mood.allCases[i % 9]
      style.contrast = Double(i * 173 % 100) / 100
      if i % 2 == 0 { style.interpret(runs[(i / 2) % runs.count]) }
      style.select(nil, avoiding: Array(history.suffix(14)), previousWorldGroup: previousWorldGroup)
      precondition(style.pair.world.group != previousWorldGroup)
      previousWorldGroup = style.pair.world.group
      precondition(style.pair.world.automatic)
      precondition(!history.suffix(14).contains(style.edition.rawValue))
      history.append(style.edition.rawValue)
      matches.insert(style.pair.id)
    }
    print(
      "3000 matches, no adjacent world families or repeats in prior 14, distinct pairs",
      matches.count)
    print(total, "Metal layouts checked")
  }
}
