import Testing

@testable import AksaraKit

@Test func phraseBoundaries() {
  let line = "We stood by the window, watching the rain"
  #expect(Phrasing(line).wide == "We stood by the window,\nwatching the rain")
  #expect(Phrasing("The streets are silver").wide == "The streets are silver")
  #expect(Phrasing("Through the open door").narrow == "Through\nthe open door")
  for text in [
    "雨過天青", "Love 🫶🏾 and stars", "بداية الليل في المدينة", "It’s a quiet evening on the bay",
  ] {
    #expect(Phrasing(text).narrow.replacingOccurrences(of: "\n", with: " ") == text)
  }
}

@Test func lyricalTiming() throws {
  let score = try Importer.read(
    "[00:01.00]Drift slowly\n[00:05.00]Fast\n[00:05.60]End", duration: 8_000_000)
  let first = try #require(score.cues.first)
  let instant = LyricMotion(cue: first, at: 1_150_000)
  #expect(instant.reveal(at: 0) > instant.reveal(at: 1))
  #expect(LyricMotion(cue: first, at: 3_000_000).reveal(at: 0.9) == 1)
  #expect(LyricMotion(cue: first, at: 5_000_000).reveal(at: 0.5) == 0)
  #expect(LyricMotion(cue: first, at: 1_150_000).reveal(at: 0.1) == instant.reveal(at: 0.1))
  let fast = LyricMotion(cue: score.cues[1], at: 5_080_000)
  #expect(fast.stagger == 0)
  #expect(fast.reveal(at: 1) == 1)
}

@Test func compositionAndDissolve() throws {
  for line in ["The streets are silver", "A wing of white", "Stay a little", "Di ujung senja"] {
    let pair = try #require(Phrasing(line).pair)
    #expect(pair.first + " " + pair.second == line)
  }
  for line in ["雨過天青", "A  pause", "hello\nworld", "أرض الهدوء", "L'été 🌖"] {
    #expect(Phrasing(line).pair == nil)
  }
  let score = try Importer.read("[00:00.00]Silver\n[00:04.00]Rain", duration: 8_000_000)
  let cue = score.cues[0]
  let boundary = LyricMotion(cue: cue, at: cue.end)
  #expect(boundary.arrival(at: 1) == 1 && boundary.release > 0 && boundary.release < 1)
  #expect(LyricMotion(cue: cue, at: cue.end + LyricMotion.trail).release == 1)
}
