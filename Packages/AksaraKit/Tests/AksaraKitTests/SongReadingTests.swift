import Testing

@testable import AksaraKit

@Test func hanPhrasesKeepWrittenPauses() throws {
  let song = try Importer.read(
    "[00:00]遠方  月光落在海面上\n[00:04]遠方　月光落在海面上\n[00:08]遠方月光落在海面上", duration: 12_000_000)
  #expect(song.cues.allSatisfy { $0.phrasing.han })
  #expect(song.cues[0].phrasing.hanPause == 2..<4)
  #expect(song.cues[1].phrasing.hanPause == 2..<3)
  #expect(song.cues[2].phrasing.hanPause == nil)
  #expect(song.reading.lines[0].accent == 4)
  #expect(song.reading.lines[0].intensity == song.reading.lines[2].intensity)
  #expect(!Phrasing("遠方 a song").han)
  #expect(!Phrasing("雲 飛 雨").han)
}

@Test func readingsFollowWordsAndCadence() throws {
  let slow = try Importer.read(
    "[00:00]Quietly in the rain\n[00:06]月光下的海\n[00:12]夢裡的星星", duration: 18_000_000
  ).reading
  let fast = try Importer.read(
    "[00:00]Run, run, run!\n[00:01]The city lights\n[00:02]Run, run, run!", duration: 3_000_000
  ).reading
  #expect(fast.pace > slow.pace)
  #expect(slow.lines[0].mood == .water && slow.lines[1].accent == 0)
  #expect(slow.lines[2].mood == .night)
  #expect(fast.lines[0].refrain && fast.lines[2].refrain)
  #expect(fast.lines[1].mood == .city && !fast.lines[1].refrain)
  #expect(fast.lines[0].intensity > slow.lines[0].intensity)
  #expect(SongReading.titleMood("Senja di taman") == .earth)
  #expect(SongReading.titleMood("過火") == .force)
  #expect(SongReading.titleMood("X42") == nil)
}

@Test func gapsAndChineseRefrains() throws {
  let song = try Importer.read("[00:00]想念你\n[00:03]\n[00:06]想念你\n[00:08]明天", duration: 11_000_000)
  #expect(song.reading.lines.count == song.cues.count)
  #expect(song.reading.lines[1].opening && song.reading.lines[1].refrain)
  #expect(!song.reading.lines[2].opening && song.reading.lines[2].mood == nil)
}
