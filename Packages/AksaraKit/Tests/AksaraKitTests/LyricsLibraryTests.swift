import Foundation
import Testing

@testable import AksaraKit
@testable import AksaraServices

private let file = Recording(title: "A+B & 夜", artist: "B", album: "CD", duration: 40_250_000)
private let appID = "demo-identifier"
private typealias Failure = LyricsLibrary.Failure

private func fixture(_ overrides: [String: Any] = [:]) throws -> Data {
  let fields: [String: Any] = [
    "trackName": file.title, "artistName": "b", "albumName": "CD", "duration": 40,
    "instrumental": false, "syncedLyrics": "[00:00.25]First\n[00:02.00]Second",
  ]
  return try JSONSerialization.data(withJSONObject: fields.merging(overrides) { _, new in new })
}

@Test func libraryRequest() throws {
  let request = try LyricsLibrary.request(file, appID: appID, version: "1.0")
  let url = try #require(request.url)
  #expect(url.absoluteString.hasPrefix("https://lrclib.net/api/get?track_name=A%2BB%20%26%20"))
  #expect(url.absoluteString.hasSuffix("&album_name=CD&duration=40.25"))
  #expect(request.httpMethod == "GET")
  #expect(
    request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Aksara v1.0 (https://lrclib.net/")
      == true)
  #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
  #expect(request.value(forHTTPHeaderField: "Lrclib-App-Id") == appID)
  #expect(throws: Failure.invalid) {
    try LyricsLibrary.request(file, appID: "unsafe\nheader", version: "1")
  }
}

@Test func libraryTiming() async throws {
  let data = try fixture(["hasWordSync": true, "lyricsfile": "invalid"])
  let library = LyricsLibrary { _ in .init(status: 200, data: data) }
  let result = try await library.lookup(file, appID: appID)
  #expect(result.score?.indices(at: 250_000) == [0])
  #expect(result.score?.indices(at: 2_000_000) == [1])
  #expect(result.text == "First\nSecond")
  let plain = try fixture(["syncedLyrics": NSNull(), "plainLyrics": "Reading only"])
  #expect(try LyricsLibrary.match(plain, to: file).score == nil)
  let words = """
    version: "1.0"
    lines:
      - text: "A"
        start_ms: 100
        words:
          - text: "A"
            start_ms: 100
    """
  let timed = try fixture(["hasWordSync": true, "lyricsfile": words])
  #expect(try LyricsLibrary.match(timed, to: file).score?.cues.first?.spans.count == 1)
}

@Test func libraryRejectsOtherEditions() throws {
  for change: [String: Any] in [
    ["duration": 42.051], ["trackName": "Other"], ["artistName": "X"], ["albumName": "Live"],
  ] {
    let data = try fixture(change)
    #expect(throws: Failure.mismatch) { try LyricsLibrary.match(data, to: file) }
  }
  #expect(throws: Failure.instrumental) {
    try LyricsLibrary.match(fixture(["instrumental": true]), to: file)
  }
  #expect(throws: Failure.malformed) { try LyricsLibrary.match(Data(), to: file) }
}

private actor Counter {
  var count = 0
  func increment() -> Int {
    count += 1
    return count
  }
}
@Test func libraryFailures() async {
  let hits = Counter()
  let missing = LyricsLibrary { _ in
    _ = await hits.increment()
    return .init(status: 404)
  }
  for _ in 0..<2 {
    await #expect(throws: Failure.missing) { try await missing.lookup(file, appID: appID) }
  }
  // Cache both 404s, so the second lookup issues no network requests.
  #expect(await hits.count == 2)
  let offline = LyricsLibrary { _ in throw URLError(.notConnectedToInternet) }
  await #expect(throws: Failure.unavailable) { try await offline.lookup(file, appID: appID) }
  let busy = LyricsLibrary { _ in .init(status: 429, retryAfter: 90) }
  await #expect(throws: Failure.limited(90)) { try await busy.lookup(file, appID: appID) }
}

@Test func libraryRetryAndCancel() async throws {
  let hits = Counter()
  let library = LyricsLibrary { _ in
    if await hits.increment() == 1 { return .init(status: 503, retryAfter: 1) }
    return .init(status: 200, data: try fixture())
  }
  let start = ContinuousClock.now
  _ = try await library.lookup(file, appID: appID)
  #expect(start.duration(to: .now) >= .seconds(1))
  #expect(await hits.count == 2)
  let slow = LyricsLibrary { _ in
    try await Task.sleep(for: .seconds(10))
    return .init(status: 404)
  }
  let task = Task { try await slow.lookup(file, appID: appID) }
  try await Task.sleep(for: .milliseconds(50))
  await #expect(throws: Failure.busy) { try await slow.lookup(file, appID: appID) }
  task.cancel()
  await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func repeatedDuoCredits() throws {
  var recording = file
  recording.artist = "B & C"
  let data = try fixture(["artistName": "B & C, B, C"])
  #expect(try LyricsLibrary.match(data, to: recording).score != nil)
  #expect(throws: Failure.mismatch) {
    try LyricsLibrary.match(fixture(["artistName": "B & C, D"]), to: recording)
  }
}

private func results(_ rows: [[String: Any]]) throws -> Data {
  let list = try rows.enumerated().map { i, row in
    try JSONSerialization.jsonObject(with: fixture(row.merging(["id": i + 1]) { id, _ in id }))
  }
  return try JSONSerialization.data(withJSONObject: list)
}

@Test func libraryFallbackUsesManualSearchAndChoosesClosestConfirmedRelease() async throws {
  let rows = try results([
    ["artistName": "Other", "duration": 40.25],
    ["trackName": "A+B & 夜 (Live)", "duration": 40.25],
    ["albumName": "Live in Paris", "duration": 40.25],
    ["albumName": "Compilation", "duration": 40.25],
    ["duration": 40.99], ["duration": 40.1, "syncedLyrics": "[00:02]Right release"],
    ["duration": 40.26, "instrumental": true],
    ["duration": 40.25, "syncedLyrics": "not timed"],
    ["duration": "unreadable"],
  ])
  let hits = Counter()
  let library = LyricsLibrary { request in
    let count = await hits.increment()
    let url = try #require(request.url)
    #expect(request.value(forHTTPHeaderField: "Lrclib-App-Id") == appID)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(!url.absoluteString.contains("privateTrackID"))
    if count == 1 {
      #expect(url.path == "/api/get")
      return .init(status: 404)
    }
    #expect(url.path == "/api/search")
    #expect(url.absoluteString.contains("track_name=A%2BB%20%26%20"))
    #expect(!url.absoluteString.contains("album_name") && !url.absoluteString.contains("duration"))
    return .init(status: 200, data: rows)
  }
  var song = file
  song.id = "privateTrackID"
  let found = try await library.lookup(song, appID: appID)
  #expect(found.score?.cues.first?.text == "Right release")
  #expect(await hits.count == 2)
  let manual = try await library.alternatives(song, appID: appID)
  #expect(manual.contains { $0.result.score?.cues == found.score?.cues })
  #expect(manual.contains { $0.artist == "Other" })
}

@Test func libraryKeepsPlainUnlessTimedAndPreservesWrongEditionGuard() async throws {
  let plain = try fixture(["syncedLyrics": NSNull(), "plainLyrics": "Reader fallback"])
  let mismatched = try fixture(["albumName": "Another edition"])
  let valid = try results([["albumName": "CD (Deluxe)"]])
  for exact in [plain, mismatched] {
    let service = LyricsLibrary { request in
      .init(status: 200, data: request.url?.path == "/api/get" ? exact : valid)
    }
    #expect(try await service.lookup(file, appID: appID).score?.cues.count == 2)
  }
  let wrong = try results([
    ["artistName": "B, X"], ["albumName": "Live"], ["trackName": file.title + " (Radio Edit)"],
    ["trackName": file.title + " - Remix"], ["duration": 42.051],
    ["trackName": file.title + " (feat. Unknown)"],
  ])
  let safe = LyricsLibrary { request in
    .init(status: 200, data: request.url?.path == "/api/get" ? plain : wrong)
  }
  let result = try await safe.lookup(file, appID: appID)
  #expect(result.score == nil && result.text == "Reader fallback")
}

// Release metadata from the two reported searches. The cue text and clocks
// are synthetic, and the player lengths exercise the boundaries of lookup.
@Test(arguments: [243_100_000, 240_000_000] as [Micros])
func libraryFindsSoundtrackSingle(length: Micros) async throws {
  let title = "Terlalu Berharap"
  let single = title + #" (From "Love Knots")"#
  let song = Recording(title: title, artist: "Rossa", album: "Collection", duration: length)
  let rows = try results(
    [
      ["trackName": single, "albumName": single, "duration": 244],
      [
        "trackName": single, "albumName": "Love Knots (Original Soundtrack)", "duration": 244,
        "syncedLyrics": "[00:00.30]FIRST!\n[00:02.10]Second",
      ],
      ["trackName": title, "albumName": title, "duration": 245, "syncedLyrics": "[00:06]Third"],
      [
        "trackName": title, "albumName": "Another Journey : The Beginning", "duration": 246,
        "syncedLyrics": "[00:07]Fourth",
      ],
    ].map { $0.merging(["artistName": song.artist]) { _, name in name } })
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  let options = try await library.alternatives(song, appID: appID)
  #expect(options.count == 4)
  let automatic = try await library.lookup(song, appID: appID, credits: song.artist)
  #expect(automatic.score?.cues == options.first?.result.score?.cues)
}

@Test(arguments: [false, true])
func libraryFindsSharedTimingAcrossReleases(reverse: Bool) async throws {
  let title = "Mencari Cinta Sejati"
  let song = Recording(
    title: title, artist: "Cakra Khan", album: "Collection", duration: 220_300_000)
  let soundtrack = "Rudy Habibie (Original Motion Picture Soundtrack)"
  let releases: [[String: Any]] = [
    ["albumName": soundtrack + " - EP", "syncedLyrics": "[00:02]One\n[00:09]Two"],
    ["albumName": title, "syncedLyrics": "[00:02.08]One!\n[00:09.05]Two"],
    ["albumName": soundtrack, "syncedLyrics": "[00:02]One\n[00:09]Two"],
    ["albumName": "3:41", "syncedLyrics": "[00:11]Late\n[00:19]Clock"],
    ["albumName": "null", "artistName": "Song, Cakra Khan"],
  ]
  let entries = releases.enumerated().map { i, row in
    row.merging(["id": i + 1, "trackName": title, "artistName": song.artist, "duration": 220]) {
      original, _ in original
    }
  }
  let rows = try results(reverse ? entries.reversed() : entries)
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  let found = try await library.lookup(song, appID: appID)
  let first = try #require(found.score?.cues.first)
  #expect(first.start == 2_080_000)
}

@Test func libraryMatchesSingleAcousticVersionWithoutDroppingEdition() async throws {
  let title = "Don't Give Up on Me"
  let artist = "Amber Leigh Irish"
  let song = Recording(
    title: title + " - Acoustic", artist: artist, album: title, duration: 196_120_000)
  let rows = try results([
    [
      "trackName": title + " (Acoustic)", "artistName": artist,
      "albumName": "Unplugged Acoustic, Vol. 4", "duration": 196,
    ]
  ])
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  let found = try await library.lookup(song, appID: appID)
  #expect(found.score?.cues.count == 2)
  let matcher = LyricMatch(song, credits: nil)
  var row = song
  for suffix in ["", " - Live", " (Acoustic Remix)", " (Piano Acoustic)", " [Cover]"] {
    row.title = title + suffix
    #expect(matcher.rank(row) == nil)
  }
  row.title = title + " [Acoustic]"
  #expect(matcher.rank(row) != nil)
  row.album = "Live Acoustic"
  #expect(matcher.rank(row) == nil)
  let studio = Recording(title: "Live Forever", artist: "Bay", album: "Day", duration: 180_000_000)
  var concert = studio
  concert.album = "Live in Paris"
  #expect(LyricMatch(studio, credits: nil).rank(concert) == nil)
}

@Test func libraryConflictingClocksStayManual() async throws {
  let rows = try results([["syncedLyrics": "[00:01]Text"], ["syncedLyrics": "[00:03]Text"]])
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  await #expect(throws: Failure.mismatch) { try await library.lookup(file, appID: appID) }
  #expect(try await library.alternatives(file, appID: appID).count == 2)
}

// The desktop player reports 246.716 s. Sorting on rounded seconds put
// the 247 s *different song* first. All timing and text here are synthetic.
@Test(arguments: [false, true])
func libraryMatchesCoverCollections(reverse: Bool) async throws {
  let artist = "Boyce Avenue"
  let source = "Cover Sessions, Vol. 2"
  let alternate = "Cover Collaborations, Volume 2"
  #if os(macOS)
    let song = try #require(
      DesktopSpotify.recording(
        id: "spotify:track:example", name: "Heaven", artist: artist, album: source,
        duration: 246_716))
  #else
    let song = Recording(title: "Heaven", artist: artist, album: source, duration: 246_716_000)
  #endif
  let entries: [[String: Any]] = [
    [
      "id": 1, "trackName": "Locked out of Heaven",
      "albumName": "New Acoustic Sessions, Vol. 5 - EP", "duration": 247,
    ],
    ["id": 2, "albumName": alternate, "duration": 246, "syncedLyrics": "[00:52]Test cue"],
    ["id": 3, "albumName": "Single", "duration": 248],
    [
      "id": 4, "trackName": "Heaven (Bryan Adams)", "albumName": "Acoustic Covers", "duration": 245,
    ],
    ["id": 5, "albumName": alternate, "duration": 250],
    ["id": 6, "albumName": source, "duration": 250],
    ["id": 7, "albumName": "4:11", "duration": 250],
  ]
  let rows = try results(
    (reverse ? entries.reversed() : entries).map {
      $0.merging(["artistName": artist, "trackName": song.title]) { original, _ in original }
    })
  // The exact endpoint can also return a longer pressing of the right album.
  let longer = try fixture([
    "trackName": song.title, "artistName": artist, "albumName": source, "duration": 250,
  ])
  let library = LyricsLibrary { request in
    if request.url?.path == "/api/get" {
      return reverse ? .init(status: 200, data: longer) : .init(status: 404)
    }
    return .init(status: 200, data: rows)
  }
  let manual = try await library.alternatives(song, appID: appID, credits: artist)
  #expect(manual.count == entries.count)
  #expect(manual.first?.id == 2)
  let found = try await library.lookup(song, appID: appID, credits: artist)
  #expect(found.score?.cues.first?.start == 52_000_000)
  #expect(found.score?.cues == manual.first?.result.score?.cues)

  // The signed-in player can supply the reissued album instead. Simulate a
  // Connect snapshot and require the same timed result through either route.
  let report = """
    {"device":{"is_active":true,"is_private_session":false,"type":"Smartphone"},
     "item":{"name":"Heaven","type":"track","artists":[{"name":"Boyce Avenue"}],
             "album":{"name":"\(alternate)"},"duration_ms":246716},
     "progress_ms":52000,"is_playing":true}
    """
  let player = try #require(PlayingTrack(body: Data(report.utf8), sent: 0, received: 0))
  let signedIn = try await library.lookup(player.song, appID: appID, credits: player.artists)
  #expect(signedIn.score?.cues == found.score?.cues)
}

private func connectTrack(_ song: Recording, guest: String? = nil) throws -> PlayingTrack {
  let artists = ([song.artist] + (guest.map { [$0] } ?? [])).map { ["name": $0] }
  let item: [String: Any] = [
    "name": song.title, "type": "track", "artists": artists,
    "album": ["name": song.album], "duration_ms": song.duration / 1000,
  ]
  let report: [String: Any] = [
    "device": ["is_active": true, "is_private_session": false, "type": "Smartphone"],
    "item": item, "progress_ms": 89_000, "is_playing": true,
  ]
  let body = try JSONSerialization.data(withJSONObject: report)
  return try #require(PlayingTrack(body: body, sent: 0, received: 0))
}

// The local Spotify player reports 241123 ms. Only one of the nearby
// results has the same album and full credits. All cue text is synthetic.
@Test(arguments: [false, true])
func libraryMatchesExactReleaseAcrossPlayers(reverse: Bool) async throws {
  let title = "那些你很冒險的夢"
  let artist = "JJ Lin"
  let album = "學不會"
  #if os(macOS)
    let song = try #require(
      DesktopSpotify.recording(
        id: "spotify:track:example", name: title, artist: artist, album: album, duration: 241_123))
  #else
    let song = Recording(title: title, artist: artist, album: album, duration: 241_123_000)
  #endif
  let entries: [[String: Any]] = [
    ["id": 101, "duration": 244, "syncedLyrics": "[00:15]Start\n[01:52]Marker\n[02:05]End"],
    ["artistName": "JJ Lin 林俊傑", "albumName": "學不會 Never Learn", "duration": 244],
    ["artistName": "JJ Lin (林俊傑)", "albumName": "Lost N Found (學不會)", "duration": 245],
    ["artistName": "林俊傑 JJ Lin", "duration": 246],
    ["duration": 253],
    ["trackName": title + " (JJ20版)", "duration": 288],
    ["trackName": title + " (JJ20版)", "duration": 322],
  ]
  let rows = try results(
    (reverse ? entries.reversed() : entries).map {
      $0.merging(["artistName": artist, "trackName": title, "albumName": album]) { old, _ in old }
    })
  let longer = try fixture([
    "trackName": title, "artistName": artist, "albumName": album, "duration": 244,
  ])
  let library = LyricsLibrary { request in
    if request.url?.path == "/api/get" {
      return reverse ? .init(status: 200, data: longer) : .init(status: 404)
    }
    return .init(status: 200, data: rows)
  }
  let choices = try await library.alternatives(song, appID: appID, credits: artist)
  #expect(choices.count == entries.count)
  #expect(choices.first?.id == 101)
  let found = try await library.lookup(song, appID: appID, credits: artist)
  let score = try #require(found.score)
  #expect(score.cues == choices.first?.result.score?.cues)
  #expect(score.duration == 241_123_000)
  #expect(score.indices(at: 113_000_000) == [1])
  #expect(score.cues.map(\.start) == [15_000_000, 112_000_000, 125_000_000])

  let player = try connectTrack(song)
  let signedIn = try await library.lookup(player.song, appID: appID, credits: player.artists)
  #expect(signedIn.score?.cues == score.cues)
}

@Test func libraryMatchesOnlyTimedSingleOnBothPlayers() async throws {
  let song = Recording(title: "嚣张", artist: "en王翊恩", album: "嚣张", duration: 250_648_000)
  let rows = try results([
    [
      "trackName": song.title, "artistName": song.artist, "albumName": song.album, "duration": 253,
      "syncedLyrics": "[00:13]Start\n[01:36]In view\n[02:04]Last",
    ]
  ])
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  let player = try connectTrack(song)
  let manual = try await library.alternatives(song, appID: appID)
  #expect(manual.count == 1)
  for (track, credits) in [(song, song.artist), (player.song, player.artists)] {
    let found = try await library.lookup(track, appID: appID, credits: credits)
    #expect(found.score?.indices(at: 97_000_000) == [1])
    #expect(found.score?.cues == manual.first?.result.score?.cues)
  }
}

@Test(arguments: [false, true])
func libraryGuestCreditsAcrossPlayers(inTitle: Bool) async throws {
  let artist = "We The Kings"
  let guest = "Elena Coats"
  let song = Recording(
    title: "Sad Song - feat. Elena Coats", artist: artist, album: "Example", duration: 222_000_000)
  let player = try connectTrack(song, guest: guest)
  let rows = try results([
    [
      "trackName": "Sad Song (feat. Someone Else)", "artistName": artist, "albumName": song.album,
      "duration": 222,
    ],
    [
      "trackName": inTitle ? "Sad Song (feat. Elena Coats)" : "Sad Song",
      "artistName": inTitle ? artist : artist + ", " + guest, "albumName": song.album,
      "duration": 224, "syncedLyrics": "[00:03]Start\n[01:28]Marker",
    ],
  ])
  for (track, credits) in [(song, song.artist), (player.song, player.artists)] {
    let matcher = LyricMatch(track, credits: credits)
    #expect(matcher.queries.last == .init(title: "Sad Song", artist: artist))
    let library = LyricsLibrary { request in
      let url = try #require(request.url)
      let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      guard url.path == "/api/search",
        fields?.contains(.init(name: "track_name", value: "Sad Song")) == true
      else { return .init(status: 404) }
      return .init(status: 200, data: rows)
    }
    let found = try await library.lookup(track, appID: appID, credits: credits)
    #expect(found.score?.indices(at: 89_000_000) == [1])
    #expect(found.score?.cues.last?.start == 88_000_000)
  }
}

@Test func libraryCloseTimingRequiresOneUnambiguousRelease() async throws {
  var song = file
  song.duration = 241_123_000
  let close: [String: Any] = ["duration": 244]
  let cases: [[[String: Any]]] = [
    [["duration": 244, "albumName": "CD - EP"]],
    [["duration": 244, "albumName": "Different album"]],
    [["duration": 244, "trackName": file.title + " (From \"Another Film\")"]],
    [["duration": 244, "syncedLyrics": "[00:10]Only one line"]],
    [["duration": 244, "syncedLyrics": "[00:10]First\n[00:10]Duplicate time"]],
    [["duration": 244, "syncedLyrics": "[00:10]First\n[00:19]..."]],
    [["duration": 244, "syncedLyrics": "[00:10]Marker\n[04:02]Outside playback"]],
    [["duration": 245]],
    [close, ["duration": 244, "syncedLyrics": "[00:08]First\n[00:14]Second"]],
  ]
  for entries in cases {
    let rows = try results(entries)
    let library = LyricsLibrary { request in
      request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
    }
    await #expect(throws: Failure.mismatch) { try await library.lookup(song, appID: appID) }
  }
}

@Test func libraryCloseTimingHasAbsoluteAndRelativeLimits() throws {
  let cues = try #require(try LyricsLibrary.match(fixture(), to: file).score?.cues)
  for (length, limit) in [(200_000_000, 3_000_000), (300_000_000, 3_500_000)] as [(Micros, Micros)] {
    var song = file
    song.duration = length
    let matcher = LyricMatch(song, credits: song.artist)
    var candidate = song
    for direction: Micros in [-1, 1] {
      candidate.duration = length + direction * limit
      let boundary = try #require(matcher.rank(candidate))
      #expect(boundary.acceptsAlone(for: length, cues: cues))
      candidate.duration += direction
      let beyond = try #require(matcher.rank(candidate))
      #expect(!beyond.acceptsAlone(for: length, cues: cues))
    }
  }
}

@Test func libraryCoverCollectionsKeepRecordingBoundaries() throws {
  let song = Recording(
    title: "Tide", artist: "Pier", album: "Winter Cover Sessions", duration: 192_250_000)
  let matcher = LyricMatch(song, credits: nil)
  var candidate = song
  candidate.album = "Coastal Covers"
  #expect(matcher.rank(candidate) != nil)
  #expect(LyricMatch(candidate, credits: nil).rank(song) != nil)
  candidate.artist = "Another Band"
  #expect(matcher.rank(candidate) == nil)
  candidate.artist = song.artist
  for label in ["High Tide", "Tide (Live)", "Tide - Acoustic", "Tide (feat. Bay)"] {
    candidate.title = label
    #expect(matcher.rank(candidate) == nil)
  }
  candidate.title = song.title
  for label in ["Cover Remixes", "Live Covers", "Acoustic Covers", "Piano Sessions", "Studio"] {
    candidate.album = label
    #expect(matcher.rank(candidate) == nil)
  }
}

@Test func libraryPrefersMatchingAlbumThenConfirmedWordTiming() async throws {
  let words = """
    version: "1.0"
    lines:
      - text: "First"
        start_ms: 250
        words:
          - text: "First"
            start_ms: 250
    """
  let rows = try results([
    ["albumName": "CD - EP", "syncedLyrics": "[00:04]Alternate"],
    ["syncedLyrics": "[00:00.25]First."],
    ["hasWordSync": true, "lyricsfile": words],
    ["syncedLyrics": "[00:09.00]Unrelated"],
  ])
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  let result = try await library.lookup(file, appID: appID)
  #expect(result.score?.cues.first?.spans.count == 1)
}

@Test func libraryLongerReleaseNeedsMatchingClocks() async throws {
  var song = file
  song.duration = 180_000_000
  let entry: [String: Any] = ["id": 123, "duration": 184]
  for other: [String: Any] in [
    ["id": 123, "duration": 184],  // Same LRCLIB record twice
    ["duration": 184, "trackName": file.title + " (Live)"],
    ["duration": 184, "artistName": "Different"],
    ["duration": 184, "syncedLyrics": "[00:10]First\n[00:13]Second"],
    ["duration": 184, "syncedLyrics": "[00:00.25]First"],
    ["duration": 176], ["duration": 186],
  ] {
    let rows = try results([entry, other])
    let library = LyricsLibrary { request in
      request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
    }
    await #expect(throws: Failure.mismatch) { try await library.lookup(song, appID: appID) }
  }
}

@Test func libraryCreditSearchRetriesAndKeepsDifferentRecordingsSeparate() async throws {
  let name = #"Night Ferry - From “North Harbour”"#
  let song = Recording(title: name, artist: "Bay", album: "Crossings", duration: 181_000_000)
  var candidate = song
  let matcher = LyricMatch(song, credits: nil)
  #expect(matcher.queries.map(\.title) == [name, "Night Ferry"])
  candidate.title = #"Night Ferry (From "North Harbour")"#
  #expect(matcher.rank(candidate) != nil)
  for title in [
    #"Night Ferry (From "South Harbour")"#, "Night Ferry (Acoustic)", "Night Ferry (Live)",
    "Night Ferry (From Home)", "Night Ferry - Radio Edit", "Night Ferry (feat. Guest)",
    #"Night Ferry (Remix) (From "North Harbour")"#,
  ] {
    candidate.title = title
    #expect(matcher.rank(candidate) == nil)
  }
  let row: [String: Any] = [
    "trackName": name, "artistName": song.artist, "duration": 181, "albumName": "Collection",
  ]
  let different = row.merging(["syncedLyrics": "[00:19]Late"]) { _, new in new }
  let ambiguous = try results([row, different])
  let original = try results([
    [
      "trackName": "Night Ferry", "artistName": song.artist, "duration": 181,
      "albumName": song.album + " - Single", "syncedLyrics": "[00:02]Original",
    ],
    ["trackName": "Night Ferry", "artistName": song.artist, "duration": 181],
  ])
  let library = LyricsLibrary { request in
    let url = try #require(request.url)
    if url.path == "/api/get" { return .init(status: 404) }
    let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    let short = fields?.contains(.init(name: "track_name", value: "Night Ferry")) == true
    return .init(status: 200, data: short ? original : ambiguous)
  }
  #expect(try await library.lookup(song, appID: appID).text == "Original")
}

@Test func libraryNoSearchForExactInstrumentalOrDeniedRequests() async throws {
  for status in [200, 401, 429] {
    let hits = Counter()
    let instrumental = try fixture(["instrumental": true])
    let library = LyricsLibrary { _ in
      _ = await hits.increment()
      return .init(status: status, data: instrumental)
    }
    let expected: Failure = status == 401 ? .invalid : status == 429 ? .limited(60) : .instrumental
    await #expect(throws: expected) { try await library.lookup(file, appID: appID) }
    #expect(await hits.count == 1)
  }
  let accurate = try fixture()
  let hits = Counter()
  let library = LyricsLibrary { _ in
    _ = await hits.increment()
    return .init(status: 200, data: accurate)
  }
  #expect(try await library.lookup(file, appID: appID).score != nil)
  #expect(await hits.count == 1)
}

@Test func librarySkipCancelsSearchDuringRateGate() async throws {
  let hits = Counter()
  let library = LyricsLibrary { _ in
    _ = await hits.increment()
    return .init(status: 404)
  }
  let task = Task { try await library.lookup(file, appID: appID) }
  for _ in 0..<50 where await hits.count == 0 { try await Task.sleep(for: .milliseconds(5)) }
  task.cancel()
  await #expect(throws: CancellationError.self) { try await task.value }
  #expect(await hits.count == 1)
}

@Test func libraryGuestAndEditionRules() throws {
  let cut = Recording(
    title: "Ferry (feat. Bay)", artist: "Water, Bay", album: "LP", duration: 120_000_000)
  let match = LyricMatch(cut, credits: nil)
  #expect(
    match.queries == [
      .init(title: cut.title, artist: cut.artist), .init(title: "Ferry", artist: "Water"),
    ])
  func row(_ title: String, _ artist: String = "Water") -> Recording {
    Recording(title: title, artist: artist, album: "LP", duration: 120_400_000)
  }
  #expect(match.rank(row("Ferry")) != nil)
  #expect(match.rank(row("Ferry [ft. Bay]")) != nil)
  for suffix in [" - feat. Bay", " – ft. Bay", " — featuring Bay"] {
    let version = LyricMatch(row("Ferry" + suffix), credits: "Water, Bay")
    #expect(version.queries.last?.title == "Ferry")
    #expect(version.rank(row("Ferry", "Water & Bay"))?.credit == true)
    #expect(version.rank(row("Ferry (feat. Other)")) == nil)
    #expect(version.rank(row("Ferry", "Water, Other")) == nil)
    #expect(version.rank(row("Ferry - feat. Bay - Piano Version")) == nil)
  }
  let band = LyricMatch(row("Ferry (feat. Bay)", "Water, Air"), credits: nil)
  var unrelated = row("Ferry")
  unrelated.album = "Other"
  #expect(band.rank(unrelated) == nil)
  #expect(match.rank(row("Ferry (feat. Other)")) == nil)
  #expect(match.rank(row("Ferry (feat. Bay) - Live")) == nil)
  #expect(match.rank(row("Ferry", "Water, Other")) == nil)
  #expect(match.rank(row("Ferry", "Bay")) == nil)
  let signed = LyricMatch(row("Ferry"), credits: "Water, Bay")
  #expect(signed.rank(cut) != nil)
  #expect(signed.rank(row("Ferry", "Water & Bay")) != nil)
  #expect(signed.rank(row("Ferry", "Water feat. Bay")) != nil)
  #expect(signed.rank(row("Ferry", "Bay & Water")) == nil)
  #expect(signed.rank(row("Ferry", "Water & Unknown")) == nil)
  #expect(signed.rank(row("Ferry (feat. Another)")) == nil)
  #expect(LyricMatch(row("Ferry - Piano Version"), credits: nil).rank(row("Ferry")) == nil)
  #expect(LyricMatch(row("Ferry (Acoustic)"), credits: nil).queries.count == 1)
}
