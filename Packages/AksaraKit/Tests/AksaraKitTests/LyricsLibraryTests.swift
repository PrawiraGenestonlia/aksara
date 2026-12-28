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
  #expect(await hits.count == 1)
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
