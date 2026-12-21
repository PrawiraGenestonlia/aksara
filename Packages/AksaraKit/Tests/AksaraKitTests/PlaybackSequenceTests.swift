import Foundation
import Testing

@testable import AksaraKit

private func spin(_ id: String, _ ms: Int = 20_000, _ timestamp: Int = 0, sent: Micros = 0) throws
  -> PlayingTrack
{
  let body = """
    {"timestamp":\(timestamp),"device":{"id":"speaker","name":"Studio","is_active":true,"is_private_session":false,"type":"Speaker"},
    "item":{"id":"\(id)","type":"track","name":"\(id)","artists":[{"name":"A"}],"duration_ms":180000},
    "progress_ms":\(ms),"is_playing":true}
    """
  return try #require(PlayingTrack(body: Data(body.utf8), sent: sent, received: sent))
}

@Test func commandedSwapRefusesDelayedReplies() throws {
  var s = PlaybackSequence()
  let a = try spin("A", 20_000, 120)
  let b = try spin("B", 0, 180, sent: 950_000)
  let c = try spin("C", 0, 160)
  s.accept(a, sent: 0, now: 0)
  s.begin(at: 200_000, requestedID: "B")
  #expect((!s.accept(b, sent: 150_000, now: 210_000)) == true)
  #expect((!s.accept(a, sent: 220_000, now: 340_000)) == true)
  #expect((!s.accept(c, sent: 350_000, now: 360_000)) == true)
  #expect((s.transient(at: 500_000)) == true)
  #expect(s.waiting && s.track == nil)
  #expect((s.accept(b, sent: 950_000, now: 960_000)) == true)
  #expect(s.change?.began == 200_000 && s.change?.confirmed == 960_000)
  #expect(!s.interrupted && s.track?.song == b.song)
  #expect((!s.accept(a, sent: 970_000, now: 1_000_000)) == true)
  #expect((!s.accept(b, sent: 600_000, now: 1_010_000)) == true)
  #expect(s.track?.song == b.song)
}

@Test func naturalChangeRejectsEchoAndAllowsDeliberatePrevious() throws {
  let a = try spin("A")
  let b = try spin("B")
  var s = PlaybackSequence()
  s.accept(a, sent: 0, now: 0)
  #expect(s.change == nil)
  s.accept(b, sent: 1_000_000, now: 1_010_000)
  #expect(s.change?.outgoing == "A" && s.change?.confirmed == 1_010_000)
  #expect((!s.accept(a, sent: 1_020_000, now: 1_030_000)) == true)
  #expect(s.track?.song == b.song)
  s.begin(at: 1_050_000, backwards: true)
  #expect((s.accept(a, sent: 1_100_000, now: 1_110_000)) == true)
  #expect(s.track?.song == a.song)
  #expect(s.change?.backwards == true)
  s.begin(at: 1_200_000, backwards: true)
  let restart = try spin("A", 30, sent: 1_300_000)
  #expect((s.accept(restart, sent: 1_300_000, now: 1_310_000)) == true)
  #expect(s.track?.position(at: 1_310_000) == 40_000)
}

@Test func gapsAndFailuresRecover() throws {
  let a = try spin("A")
  var s = PlaybackSequence()
  #expect((!s.transient(at: 0)) == true)
  s.accept(a, sent: 0, now: 10)
  #expect((s.transient(at: 100)) == true)
  #expect(s.interrupted && s.snapshot != nil)
  s.accept(a, sent: 200, now: 300)
  #expect(!s.interrupted && s.change == nil)
  s.begin(at: 400)
  #expect(s.track == nil)
  s.cancel()
  #expect(s.track?.song == a.song)
  s.begin(at: 600)
  #expect((s.transient(at: 1_000)) == true)
  #expect((s.transient(at: 4_000_000)) == true)
  #expect((!s.transient(at: 6_000_000)) == true)
  #expect(!s.waiting && s.snapshot == nil)
}

@Test func arrivalDoesNotReplayDepartureOrSpinWhenStill() throws {
  let a = try spin("A")
  let b = try spin("B")
  var s = PlaybackSequence()
  s.accept(a, sent: 0, now: 0)
  s.begin(at: 1_000_000, backwards: true)
  let leaving = RecordMotion(s.change, at: 1_210_000)
  #expect(leaving.direction == -1 && leaving.exit > 0 && leaving.exit < 1)
  #expect(leaving.arrival > 0 && leaving.arrival < 0.1 && leaving.lift == 1)
  let waiting = RecordMotion(s.change, at: 2_000_000)
  #expect(waiting.exit == 1 && waiting.arrival == 0.58 && waiting.visibility == 1)
  s.accept(b, sent: 2_000_000, now: 2_010_000)
  #expect(RecordMotion(s.change, at: 2_010_000).arrival == waiting.arrival)
  let next = RecordMotion(s.change, at: 2_240_000)
  #expect(next.exit == 1 && next.arrival > 0 && next.arrival < 1)
  let end = RecordMotion(s.change, at: 2_850_000)
  #expect(end.arrival == 1 && end.visibility == 0 && end.lift == 0)
  let reduced = RecordMotion(s.change, at: 2_010_001, still: true)
  #expect(reduced.exit == 1 && reduced.arrival == 1 && reduced.visibility == 0)
}

@Test func skipPrivateAndUnusableSpeakers() throws {
  let json = """
    [{"id":"","name":"Missing","type":"Computer","is_restricted":false,"is_private_session":false},
    {"id":"R","name":"Locked","type":"Computer","is_restricted":true,"is_private_session":false},
    {"id":"P","name":"Private","type":"Computer","is_restricted":false,"is_private_session":true},
    {"id":"S","name":"Remote","type":"Speaker","is_restricted":false,"is_private_session":false}]
    """
  let devices = try JSONDecoder().decode([Endpoint].self, from: Data(json.utf8))
  #expect(devices.filter(\.controllable).map(\.name) == ["Remote"])
  for id in ["", "R", "P", "gone"] {
    #expect(Endpoint.select(devices, platform: .mac, pinned: id) == nil)
  }
  #expect(Endpoint.select(devices, platform: .mac, pinned: "S")?.name == "Remote")
}

@Test func secondNextRejectsFirstSkipEcho() throws {
  var series = PlaybackSequence()
  let a = try spin("A")
  let b = try spin("B")
  let c = try spin("C")
  series.accept(a, sent: 0, now: 0)
  series.begin(at: 10_000)
  let acceptedFirstSkip = series.accept(b, sent: 500_000, now: 550_000)
  #expect(acceptedFirstSkip)
  series.begin(at: 560_000)
  let rejectedFirstEcho = !series.accept(a, sent: 700_000, now: 710_000)
  #expect(rejectedFirstEcho)
  #expect(series.waiting && series.track == nil)
  let acceptedSecondSkip = series.accept(c, sent: 910_000, now: 980_000)
  #expect(acceptedSecondSkip)
  let rejectedSecondEcho = !series.accept(b, sent: 1_040_000, now: 1_120_000)
  #expect(rejectedSecondEcho)
  #expect(series.track?.song == c.song)
  #expect(series.change?.outgoing == b.song.title)
  #expect((series.change?.outgoingPosition ?? 0) > 0)
}

@Test func selectedRecordNeverDropsOutOnLanding() throws {
  var sequence = PlaybackSequence()
  sequence.accept(try spin("Last song"), sent: 0, now: 0)
  sequence.begin(at: 300_000, fromShelf: true, sleeve: "Album")
  let initial = RecordMotion(sequence.change, at: 300_000)
  #expect(initial.arrival == 1 && initial.placement == 0)
  #expect(sequence.change?.outgoing == nil && sequence.change?.sleeve == "Album")
  let first = try spin("First track", 0, 2)
  let accepted = sequence.accept(first, sent: 1_400_000, now: 1_500_000)
  #expect(accepted)
  var last = 0.0
  for frame in 0...60 {
    let motion = RecordMotion(sequence.change, at: 1_500_000 + Int64(frame) * 16_667)
    #expect(motion.arrival == 1 && motion.placement >= last)
    if frame < 35 { #expect(motion.visibility == 1) }
    last = motion.placement
  }
  #expect(last == 1)
  #expect(RecordMotion(sequence.change, at: 1_500_000, still: true).placement == 1)
  sequence.begin(at: 2_600_000)
  #expect(sequence.change?.sleeve == nil)
}
