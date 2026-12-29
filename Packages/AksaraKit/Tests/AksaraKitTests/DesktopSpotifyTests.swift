#if os(macOS)
  import AksaraKit
  @testable import AksaraServices
  import Foundation
  import Testing

  // Build the actual Apple event but never send one or request permission.
  @Test func desktopRequestsOnlyReadProperties() throws {
    let code = DesktopSpotify.code
    for (name, track) in [("pPos", false), ("pPlS", false), ("pnam", true), ("spur", true)] {
      let query = try DesktopSpotify.query(name, track: track, pid: getpid())
      #expect(query.eventClass == code("core"))
      #expect(query.eventID == code("getd"))
      let property = try #require(query.paramDescriptor(forKeyword: code("----")))
      #expect(property.descriptorType == code("obj "))
      #expect(property.forKeyword(code("seld"))?.typeCodeValue == code(name))
      let parent = try #require(property.forKeyword(code("from")))
      #expect(parent.descriptorType == code(track ? "obj " : "null"))
      if track {
        #expect(parent.forKeyword(code("seld"))?.typeCodeValue == code("pTrk"))
      }
    }
  }

  @Test func desktopSongIdentityAndDuration() throws {
    func record(_ id: String, _ length: Int) -> Recording? {
      DesktopSpotify.recording(
        id: id, name: "Night ferry", artist: "Still Water", album: "Tide", duration: length)
    }
    let song = try #require(record("spotify:track:test", 215_340))
    #expect(song.duration == 215_340_000)
    #expect(song.id == "test")
    #expect(record("spotify:track:test", 215)?.duration == 215_000_000)
    #expect(record("spotify:episode:test", 140) == nil)
    #expect(record("spotify:ad:test", 30) == nil)
    #expect(record("spotify:track:", 45) == nil)
    #expect(record("spotify:track:test", 0) == nil)
    #expect(record("https://open.spotify.com/track/test?si=unused", 215)?.id == "test")
    #expect(record("https://unrelated.invalid/track/test", 215) == nil)
    #expect(record("spotify:track:bad:uri", 215) == nil)
  }

  @Test func desktopReadingDiscardsMixedSamplesAndReusesStableMetadata() throws {
    var cache: Recording?
    var state = "kPSP"
    var position = 21.25
    var uri = "spotify:track:first"
    var skipDuringRead = false
    var namesRead = 0
    func sample(_ previous: PlayingTrack? = nil) throws -> PlayingTrack? {
      try DesktopSpotify.snapshot(previous: previous, cached: &cache) { property, track in
        #expect(track == (property != "pPlS" && property != "pPos"))
        switch property {
        case "pPlS": return .init(enumCode: DesktopSpotify.code(state))
        case "spur": return .init(string: uri)
        case "pnam":
          namesRead += 1
          return .init(string: "Night ferry")
        case "pArt": return .init(string: "Still Water")
        case "pAlb": return .init(string: "Tide")
        case "pDur": return .init(int32: 215_340)
        case "pPos":
          if skipDuringRead { uri = "spotify:track:next" }
          return .init(double: position)
        default: throw DesktopSpotify.Failure.unavailable
        }
      }
    }
    let first = try #require(try sample())
    #expect(first.playing && first.song.id == "first")
    #expect(first.song.artist == "Still Water" && first.song.duration == 215_340_000)
    state = "kPSp"
    position = 76.5
    let paused = try #require(try sample(first))
    #expect(!paused.playing && namesRead == 1)
    #expect(paused.position(at: Micros(ProcessInfo.processInfo.systemUptime * 1e6)) == 76_500_000)
    skipDuringRead = true
    #expect(try sample(paused) == nil)
    #expect(cache == nil)
    skipDuringRead = false
    #expect(try sample()?.song.id == "next")
    #expect(namesRead == 2)
    uri = "spotify:episode:podcast"
    #expect(try sample() == nil)
    state = "kPSS"
    #expect(try sample() == nil)
    #expect(namesRead == 2)
  }

  @Test func desktopLyricsClockIsReadOnly() throws {
    let song = Recording(
      id: "1", title: "Night ferry", artist: "Still Water", album: "Tide", duration: 165_000_000)
    let initial = try #require(
      PlayingTrack(
        desktopSong: song, playing: true, seconds: 21.25, sampled: 1_000_000, previous: nil))
    #expect(initial.position(at: 1_250_000) == 21_500_000)
    #expect(!initial.allows(.play) && !initial.allows(.seek(0)) && !initial.allows(.next))
    #expect(!initial.canStartItem)
    let stopped = try #require(
      PlayingTrack(
        desktopSong: song, playing: false, seconds: 24.5, sampled: 2_000_000, previous: initial))
    #expect(stopped.position(at: 3_000_000) == 24_500_000)
    let seek = try #require(
      PlayingTrack(
        desktopSong: song, playing: true, seconds: 6, sampled: 4_000_000, previous: stopped))
    #expect(seek.position(at: 4_000_000) == 6_000_000)
    #expect(seek.position(at: 11_000_000) == nil)
    for invalid in [Double.nan, .infinity, -1, 166] {
      #expect(
        PlayingTrack(desktopSong: song, playing: true, seconds: invalid, sampled: 0, previous: nil)
          == nil)
    }
  }
#endif

#if os(macOS)
  @Test func desktopAndSignedInSpotifyFindSameTimedVersion() async throws {
    let local = try #require(
      DesktopSpotify.recording(
        id: "spotify:track:temporaryID", name: "Winter Ferry (feat. Bay)",
        artist: "Water, Bay", album: "Dawn", duration: 120))
    let payload = """
      {"device":{"is_active":true,"is_private_session":false,"type":"Speaker"},
       "item":{"id":"temporaryID","name":"Winter Ferry (feat. Bay)","type":"track",
       "artists":[{"name":"Water"},{"name":"Bay"}],"album":{"name":"Dawn"},
       "duration_ms":120380},"currently_playing_type":"track","progress_ms":3000,"is_playing":true}
      """
    let web = try #require(PlayingTrack(body: Data(payload.utf8), sent: 0, received: 1))
    #expect(local.id == web.song.id && local.artist == web.artists && web.song.artist == "Water")
    let item = """
      {"id":2,"trackName":"Winter Ferry","artistName":"Water","albumName":"Dawn",
       "instrumental":false,"duration":120,"syncedLyrics":"[00:00]Night ferry\\n[00:04]Harbour lights"}
      """
    let service = LyricsLibrary { request in
      let url = try #require(request.url)
      let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      #expect(!url.absoluteString.contains("temporaryID"))
      if url.path == "/api/get" { return .init(status: 404) }
      let short =
        fields.contains(.init(name: "track_name", value: "Winter Ferry"))
        && fields.contains(.init(name: "artist_name", value: "Water"))
      return .init(status: 200, data: Data((short ? "[" + item + "]" : "[]").utf8))
    }
    let a = try await service.lookup(local, appID: "test-fixture", credits: local.artist)
    let b = try await service.lookup(web.song, appID: "test-fixture", credits: web.artists)
    let first = try #require(a.score)
    let second = try #require(b.score)
    #expect(first.cues == second.cues)
    #expect(first.seed == second.seed && first.reading.pace == second.reading.pace)
  }
#endif
