import Foundation
import Testing

@testable import AksaraKit

@Test func boundaries() throws {
  for delta: Micros in [0, 37_000] {
    let ms = 625 + delta / 1000
    let source = "\u{feff}[offset:+100]\r\n[00:05.3125]\r\n[00:00.\(ms)][00:10]Tiède 👨‍👩‍👧‍👦"
    let s = try Importer.read(source, duration: 30_000_000)
    #expect(s.indices(at: 524999 + delta).isEmpty)
    #expect(s.indices(at: 525000 + delta) == [0])
    #expect(s.indices(at: 5_212_499) == [0])
    #expect(s.indices(at: 5_212_500).isEmpty)
    #expect(s.indices(at: 17_900_000).isEmpty)
    #expect(s.cues.last?.occurrence == 2)
  }
}
@Test func inline() throws {
  let s = try Importer.read("[00:00][00:04]<00:00>花 <00:01>開<00:02>", duration: 8_000_000)
  #expect(s.cues.last?.spans.last?.start == 5_000_000)
  #expect(s.cues.last?.spans.first?.text == "花 ")
  #expect(s.indices(at: 2_000_000).isEmpty)
}
@Test func xml() throws {
  let raw = """
    <tt xmlns="http://www.w3.org/ns/ttml" xml:lang="zh"><body><div>
    <p begin="0s" end="00:00:06"><span begin="0" end="5.3125s">好</span></p>
    <p begin="2s" end="4s">echo</p></div></body></tt>
    """
  let s = try Importer.read(raw, format: "ttml", duration: 8_000_000)
  #expect(s.cues.first?.spans.first?.end == 5_312_500)
  #expect(s.indices(at: 2_000_000) == [0, 1])
  #expect(s.indices(at: 4_000_000) == [0])
  #expect(throws: Error.self) {
    try Importer.read("<!DOCTYPE test>" + raw, format: "ttml", duration: 8_000_000)
  }
}
@Test func yaml() throws {
  let raw = """
    version: "1.0"
    lines:
      - text: "A 花"
        start_ms: 100
        words:
          - text: "A "
            start_ms: 100
          - text: "花"
            start_ms: 800
    """
  let score = try Importer.read(raw, format: "yaml", duration: 5_000_000)
  #expect(score.cues.first?.spans.count == 2)
  #expect(score.cues.first?.spans.last?.explicitEnd == false)
  #expect(throws: Error.self) {
    try Importer.read(
      raw.replacingOccurrences(of: "1.0", with: "2.0"), format: "yaml", duration: 5_000_000)
  }
}
@Test func timeline() {
  var t = Timeline()
  for (i, h, p) in [(1, 1, 20), (2, 3, 22), (3, 7, 7)] as [(Int64, Int64, Int64)] {
    let a = Anchor(
      epoch: 1, sequence: i, host: h * 1_000_000, position: p * 1_000_000, duration: 30_000_000,
      playing: i == 1, error: 10)
    #expect(t.push(a) == true)
    #expect(!t.push(a) == true)
  }
  for (host, media) in [
    (3_000_000, 21_730_000), (3_270_000, 22_000_000), (7_269_999, 22_000_000),
    (7_270_000, 7_000_000),
  ] as [(Int64, Int64)] {
    #expect(t.sample(host: host, residual: 270000) == media)
  }
  #expect(t.sample(host: 11_000_000, lease: 4_000_000) == nil)
  for i in 2...22 {
    #expect(
      t.push(
        Anchor(
          epoch: Micros(i), sequence: 1, host: 9_000_000, position: 0, duration: 100, playing: true,
          error: 0)) == true)
  }
  #expect(
    !t.push(
      Anchor(
        epoch: 2, sequence: 3, host: 10_000_000, position: 90, duration: 100, playing: true,
        error: 0)) == true)
}
@Test func precision() throws {
  let xs = (0..<8).compactMap { i in Exchange(0, 200, 210, 210 + Int64(i) * 1000) }
  #expect(Exchange.estimate(xs)?.offset == -400)
  #expect(Exchange(0, 100, 400, 10) == nil)
  for (age, e, tier) in [
    (0, 150000, Tier.accent), (2_000_000, 0, .line), (0, 650001, .ambient),
    (4_000_000, 0, .ambient),
  ] {
    #expect(
      Tier.select(trusted: true, age: Micros(age), error: Micros(e), validated: true, density: 4.8)
        == tier)
  }
}
@Test func policyAndIdentity() {
  let all: Permission = [.display, .relay, .lookup]
  #expect(!all.allowed(lyrics: all, consent: all, fresh: true, trusted: false).contains(.relay))
  #expect(all.allowed(lyrics: all, consent: all, fresh: false, trusted: true).isEmpty)
  let a = Recording(title: "Rumah", artist: "N", duration: 5_000_000)
  var b = a
  #expect(a.resolve([a, b], consent: true) == nil)
  b.artist = "M"
  #expect(a.resolve([b, a], consent: true) == 1)
  b = a
  b.edition = "live"
  #expect(a.resolve([b], consent: true) == nil)
  #expect(a.resolve([a], consent: false) == nil)
}
@Test func provider() async throws {
  let provider = OfflineProvider()
  let result = try await provider.request(
    consent: true, replies: [.limited(4), .server, .offline, .found("late")]
  ) { _ in }
  #expect(result == .offline)
  let task = Task {
    try await provider.request(consent: true, replies: [.limited(10), .instrumental]) {
      try await Task.sleep(for: $0)
    }
  }
  task.cancel()
  await #expect(throws: CancellationError.self) { try await task.value }
}
@Test func blue() throws {
  for (state, service, time, want) in [
    ("stream", "LocalMusic", "5", "playing"), ("pause", "LocalMusic", "9", "paused"),
    ("play", "Other", "4", "denied"), ("stop", "", "", "clear"),
    ("play", "LocalMusic", "-1", "ambient"), ("connecting", "LocalMusic", "6", "ambient"),
  ] {
    let xml =
      "<status etag='opaque'><state>\(state)</state><service>\(service)</service><secs>\(time)</secs><totlen>20</totlen></status>"
    #expect(try BlueStatus.parse(xml).transport(approved: ["LocalMusic"], hasScore: true) == want)
  }
  #expect(throws: Error.self) { try BlueStatus.parse("<!DOCTYPE status><status/>") }
}
@Test func blind() throws {
  for (step, want) in [(2, Family.folds), (3, .tide), (4, .halo)] {
    let lines = (0..<5).map { "[00:\($0*step)]第\($0)行" }
    let a = try Importer.read(
      lines.shuffled().joined(separator: "\n"), duration: Micros(step) * 5_000_000,
      identity: UUID().uuidString)
    #expect(a.family == want)
    #expect(a.cues[2].text == "第2行")
  }
}
