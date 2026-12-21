import AksaraKit
import Testing

@Test func firstStatementAndRepriseHaveAQuietGap() throws {
  let score = try Importer.read(
    """
    [00:03]An open window
    [00:06]The dawn is rising
    [00:10]Leave a light
    [00:14]Carry me home
    [00:18]
    [00:27]We breathe
    [00:30]Leave a light
    [00:34]Carry me home
    [00:39]At last
    """, duration: 50_000_000)
  let accents = score.journey.accents
  #expect(accents.filter { $0 == .statement }.count == 1)
  #expect(accents.filter { $0 == .returnPhrase }.count == 1)
  let first = try #require(accents.firstIndex(of: .statement))
  let last = try #require(accents.firstIndex(of: .returnPhrase))
  #expect(score.cues[first].motif == score.cues[last].motif)
  #expect(score.leadIn(at: 0) == 1)
  #expect(score.leadIn(at: 3_000_000) == 0)
  #expect(score.leadIn(at: 22_000_000) == 0)
  #expect(score.leadIn(at: 49_000_000) == 0)
  #expect(score.journey.frame(at: 36_000_000).reprise)
  #expect(!score.journey.frame(at: 13_000_000).reprise)
  #expect(Score.instrumental?.indices(at: 230_000_000) == [])
}
@Test(arguments: [
  "不再愛我", "失去你的溫暖", "愛過卻回不去", "离开我", "tidak lagi cinta", "tak bisa bersama", "selamat tinggal",
  "say goodbye", "without you", "떠난 사람", "さよなら", "sin ti",
])
func lossOverridesIsolatedWords(_ phrase: String) throws {
  let result = try #require(LyricContext.read(phrase))
  #expect(result.valence < 0 && result.mood == .longing)
}
@Test(arguments: ["不再孤單", "我不再难过", "tak lagi sendiri", "no longer lonely", "幸せ", "행복해"])
func reliefOverridesIsolation(_ phrase: String) throws {
  let result = try #require(LyricContext.read(phrase))
  #expect(result.valence > 0 && result.mood == .warmth)
}
@Test func weakInputDoesNotInventAScene() {
  #expect(LyricContext.read("") == nil)
  #expect(LyricContext.read("da da da") == nil)
  #expect(LyricContext.read("there is a chair") == nil)
}

@Test func extendedIntroReleasesArtworkBeforeVocals() throws {
  let score = try Importer.read("[00:25]A single gull\n[00:29]Above the mist", duration: 60_000_000)
  #expect(score.leadIn(at: 3_000_000) == 1)
  #expect(score.leadIn(at: 4_875_000) == 0.5)
  #expect(score.leadIn(at: 5_400_000) == 0)
  #expect(score.leadIn(at: 11_000_000, still: true) == 0)
  #expect(score.leadIn(at: 22_900_000) == 0)
  #expect(Score.opening(at: 5_700_000) == 0)
}
