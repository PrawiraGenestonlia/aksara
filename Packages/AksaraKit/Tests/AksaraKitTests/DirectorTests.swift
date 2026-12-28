import Foundation
import Testing

@testable import AksaraKit
@testable import AksaraServices

@Test func sectionTimingAndReprise() throws {
  let score = try Importer.read(
    """
    [00:01.20]Lights in the shallows
    [00:05.00]遠方  月光落在海面上
    [00:09.20]Breathe it in
    [00:12.80]Leave a light
    [00:16.30]Carry me home
    [00:20.00]
    [00:22.40]一葉輕舟
    [00:26.60]In the quiet
    [00:30.00]Wait for the tide
    [00:33.50]Leave a light
    [00:37.00]Carry me home
    [00:41.50]The sky unfolds
    [00:46.00]
    """, duration: 49_000_000)
  let journey = score.journey
  #expect(journey.lines.count == score.cues.count)
  #expect(journey.lines[3] == .chorus && journey.lines[8] == .chorus)
  #expect(journey.lines.contains(.lift))
  #expect(journey.lines.contains(.bridge))
  #expect(journey.frame(at: 21_000_000).section == .interlude)
  #expect(journey.frame(at: 0).section == .intro)
  #expect(journey.frame(at: 48_000_000).section == .outro)
  let before = journey.frame(at: 16_000_000)
  for mark in journey.marks {
    let a = journey.frame(at: mark.time - 1)
    let b = journey.frame(at: mark.time)
    #expect(abs(a.light - b.light) < 0.0001)
    #expect(abs(a.turn - b.turn) < 0.0001)
  }
  #expect(before.light > journey.frame(at: 29_000_000).light)
  #expect(before.light == journey.frame(at: 16_000_000).light)
}

@Test func rapidLinesFinishOnTime() throws {
  let score = try Importer.read(
    "[00:00.00]Now\n[00:00.50]Into the room\n[00:02.50]A breath", duration: 6_000_000)
  for cue in score.cues.prefix(2) {
    let enter = LyricMotion(cue: cue, at: cue.start + 110_000)
    #expect(enter.arrival(at: 1) == 1 && enter.stagger == 0)
    #expect(LyricMotion(cue: cue, at: cue.end).release == 1)
  }
}

@Test func timingFollowsRecordingAndOutput() {
  let song = Recording(title: "Light", artist: "Room", album: "Dawn", duration: 40_000_000)
  let other = Recording(title: "Light", artist: "Room", album: "Live", duration: 40_000_000)
  var store = Calibration()
  let first = Calibration.key(song: song, output: "Living Room")
  let next = Calibration.key(song: song, output: "Headphones")
  store[first] = 230
  store[next] = -175
  store = Calibration(store.data)
  #expect(store[first] == 230 && store[next] == -175)
  #expect(store[Calibration.key(song: other, output: "Living Room")] == nil)
  store[first] = 90000
  #expect(store[first] == 15000)
  store[first] = nil
  #expect(store[first] == nil)
  for i in 0..<500 { store[String(i)] = i }
  #expect(store[next] == nil && store["499"] == 499)
}

@Test func alternateRecordings() async throws {
  let data = Data(
    #"""
    [
    {"id":1,"duration":44,"trackName":"A+B","artistName":"River","instrumental":false,"syncedLyrics":"[00:01.00]A first line"},
    {"id":2,"duration":41,"trackName":"A+B","artistName":"River","instrumental":false,"syncedLyrics":"[00:02.00]An alternative"},
    {"id":2,"duration":41,"trackName":"A+B","artistName":"River","instrumental":false,"syncedLyrics":"[00:02.00]An alternative"},
    {"id":3,"duration":40,"trackName":"A+B","artistName":"River","instrumental":true}
    ]
    """#.utf8)
  let library = LyricsLibrary { request in
    #expect(
      request.url?.absoluteString
        == "https://lrclib.net/api/search?track_name=A%2BB&artist_name=River")
    #expect(request.value(forHTTPHeaderField: "Lrclib-App-Id") == "public-sample")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    return .init(status: 200, data: data)
  }
  let song = Recording(title: "A+B", artist: "River", album: "Studio", duration: 40_000_000)
  let options = try await library.alternatives(song, appID: "public-sample")
  #expect(options.map(\.id) == [2, 1])
  #expect(options.first?.result.score?.cues.first?.start == 2_000_000)
}

@Test func pictureAndEmotionSurviveOnSameLine() {
  let line = "月台上我還是想念你"
  #expect(LyricContext.read(line)?.mood == .longing)
  #expect(LyricContext.settings(in: line) == [.railway])
  #expect(LyricContext.settings(in: "Hujan turun di stasiun") == [.rain, .railway])
  #expect(LyricContext.settings(in: "The trainer retrains") == [])
  #expect(LyricContext.settings(in: "Fireflies under the stars") == [.stars, .fireflies])
  #expect(LyricContext.settings(in: "歌声在舞台上") == [.stage])
}
