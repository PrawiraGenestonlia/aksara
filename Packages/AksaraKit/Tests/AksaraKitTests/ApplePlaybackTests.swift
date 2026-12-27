import Foundation
import Testing

@testable import AksaraKit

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
