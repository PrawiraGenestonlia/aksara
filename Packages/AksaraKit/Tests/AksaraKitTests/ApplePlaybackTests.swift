import Foundation
import Testing

@testable import AksaraKit
@testable import AksaraServices

private func appleRelease(_ duration: TimeInterval = 173.12, entry: String? = nil) -> Release {
  Release(
    appleMusicID: "42", name: "Homeward", detail: "Juniper", cover: nil,
    shelf: .songs, duration: duration, playlistEntryID: entry)
}

private func nativeTrack(_ seconds: Double, playing: Bool = true, length: Double = 173.12)
  -> PlayingTrack?
{
  PlayingTrack(
    appleMusic: appleRelease(length), album: "Low Tide", playing: playing,
    seconds: seconds, sampled: 1_000_000, shuffle: true, repeatMode: .track)
}

@Test func nativePlayerClock() throws {
  let track = try #require(nativeTrack(11.5))
  #expect(track.source == .appleMusic)
  #expect(track.song.duration == 173_120_000)
  #expect(track.position(at: 1_500_000) == 12_000_000)
  #expect(track.position(at: 8_000_000) == nil)
  #expect(nativeTrack(20, playing: false)?.position(at: 2_000_000) == 20_000_000)
  #expect(nativeTrack(-1)?.position(at: 1_000_000) == 0)
  #expect(nativeTrack(200)?.position(at: 1_000_000) == track.song.duration)
  #expect(nativeTrack(.nan) == nil)
  #expect(nativeTrack(4, length: .infinity) == nil)
  #expect(nativeTrack(4, length: 0) == nil)
  #expect(track.shuffle && track.repeatMode == .track)
  #expect(Release(track).uri == appleRelease().uri)
}

@Test func sourceIsolation() throws {
  let track = try #require(nativeTrack(1))
  let spotify = try JSONDecoder().decode(
    Release.self,
    from: Data(#"{"shelf":"Songs","name":"Homeward","id":"42","detail":"Juniper"}"#.utf8))
  #expect(spotify.source == .spotify)
  #expect(spotify.uri == "spotify:track:42")
  #expect(spotify.id != track.song.id)
  #expect(spotify.uri != appleRelease().uri)
  #expect(throws: FormatError.self) { try appleRelease().play(device: "speaker") }
  #expect(throws: FormatError.self) { try spotify.play(device: "speaker", parent: appleRelease()) }
  for command: PlaybackCommand in [
    .pause, .play, .next, .previous, .shuffle(true), .repeatMode(.context), .seek(0),
  ] {
    #expect(track.allows(command))
    #expect(command.request(for: track) == nil)
  }
}

@Test func duplicatePlaylistOccurrencesStaySelectable() {
  let occurrences = [appleRelease(entry: "first"), appleRelease(entry: "second")]
  let page = LibraryPage(entries: occurrences, next: 2)
  #expect(page.entries[0].id == page.entries[1].id)
  #expect(page.entries[0].playlistEntryID != page.entries[1].playlistEntryID)
  #expect(page.next == 2)
}

@Test func nativeClockDrivesMatchedLyricsWithoutProviderIdentifiers() async throws {
  let sample = try #require(nativeTrack(2.25))
  let request = try LyricsLibrary.request(sample.song, appID: "fixture-id", version: "1.0")
  let url = try #require(request.url)
  let fields = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
  #expect(fields.map(\.name) == ["track_name", "artist_name", "album_name", "duration"])
  #expect(fields.map(\.value) == ["Homeward", "Juniper", "Low Tide", "173.12"])
  #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
  #expect(request.value(forHTTPHeaderField: "Music-User-Token") == nil)
  #expect(request.value(forHTTPHeaderField: "Lrclib-App-Id") == "fixture-id")
  let reply = Data(
    #"{"trackName":"Homeward","artistName":"Juniper","albumName":"Low Tide","duration":173.12,"instrumental":false,"syncedLyrics":"[00:00.00]Dusk\n[00:03.00]A light on the pier"}"#
      .utf8)
  let library = LyricsLibrary { _ in .init(status: 200, data: reply) }
  let match = try await library.lookup(sample.song, appID: "fixture-id")
  let score = try #require(match.score)
  let before = try #require(sample.position(at: 1_749_999))
  let after = try #require(sample.position(at: 1_750_000))
  #expect(score.indices(at: before) == [0])
  #expect(score.indices(at: after) == [1])
  let paused = try #require(nativeTrack(2.25, playing: false))
  #expect(score.indices(at: try #require(paused.position(at: 3_000_000))) == [0])
  let seek = try #require(nativeTrack(9))
  #expect(score.indices(at: try #require(seek.position(at: 1_000_000))) == [1])
  // A final line with no explicit end clears after eight seconds.
  let breakTime = try #require(nativeTrack(11))
  #expect(score.indices(at: try #require(breakTime.position(at: 1_000_000))).isEmpty)
}
