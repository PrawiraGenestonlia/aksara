import Testing

@testable import AksaraKit

@Test func originalWorksArePlayable() {
  let works = ArtPiece.collection
  #expect(works.count == 8)
  #expect(Set(works.compactMap(\.pair)).count == works.count)
  for work in works {
    #expect(work.pair.map { LyricWorld(rawValue: $0) != nil } == true)
    #expect(work.score.cues.count == 6)
    #expect(work.score.indices(at: 0) == [0])
    #expect(work.score.indices(at: work.score.duration).isEmpty)
  }
}

@Test func personalArtIsLiteralAndBounded() throws {
  let line = try ArtPiece.inscription("  [01:00]   Morning\nmist  ")
  #expect(line.pair == nil)
  #expect(line.score.cues.first?.text == "[01:00] Morning mist")
  #expect(line.score.cues.first?.start == 0)
  #expect(line.score.cues.count == 1)
  #expect(throws: FormatError.self) { try ArtPiece.inscription(" \n\t") }
  #expect(throws: FormatError.self) { try ArtPiece.inscription(String(repeating: "日", count: 81)) }
}

@Test func exhibitionPauseAndNextRespectTheClock() {
  var clock = ExhibitionClock(at: 100)
  #expect(clock.time(at: 300) == 200)
  clock.toggle(at: 300)
  #expect(clock.time(at: 3200) == 200)
  clock.restart(at: 3600)
  #expect(clock.paused)
  #expect(clock.time(at: 4000) == 0)
  clock.toggle(at: 4200)
  #expect(clock.time(at: 4300) == 100)
}

@Test func editorAndBackgroundHoldTheWorkWithoutOverridingPause() {
  var clock = ExhibitionClock(at: 0)
  clock.suspend(true, at: 16)
  clock.suspend(false, at: 516)
  #expect(clock.time(at: 520) == 20)
  clock.toggle(at: 530)
  clock.suspend(true, at: 550)
  clock.suspend(false, at: 610)
  #expect(clock.paused)
  #expect(clock.time(at: 820) == 30)
  clock.toggle(at: 900)
  #expect(clock.time(at: 901) == 31)
}
