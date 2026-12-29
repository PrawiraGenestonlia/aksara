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

@Test func libraryConflictingClocksStayManual() async throws {
  let rows = try results([["syncedLyrics": "[00:01]Text"], ["syncedLyrics": "[00:03]Text"]])
  let library = LyricsLibrary { request in
    request.url?.path == "/api/get" ? .init(status: 404) : .init(status: 200, data: rows)
  }
  await #expect(throws: Failure.mismatch) { try await library.lookup(file, appID: appID) }
  #expect(try await library.alternatives(file, appID: appID).count == 2)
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
