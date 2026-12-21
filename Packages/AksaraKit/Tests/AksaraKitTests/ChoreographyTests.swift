import Foundation
import Testing

@testable import AksaraKit

private func plan(_ score: Score, _ i: Int, seed: Int = 10) -> Choreography {
  Choreography(
    cue: score.cues[i], line: score.reading.lines[i], section: score.journey.lines[i],
    previous: i > 0 ? score.cues[i - 1].text : nil, seed: seed)
}
@Test func inkTiming() throws {
  let score = try Importer.read(
    "[00:00]Glass in the air\n[00:04]Glass in the water\n[00:08]Go\n[00:08.44]A rest\n[00:11]\n[00:15]Open",
    duration: 20_000_000)
  let a = score.cues[0]
  let b = score.cues[1]
  let positions = (0...100).compactMap {
    Choreography.transfer(from: a, to: b, at: 3_488_000 + Micros($0) * 12_520)
  }
  #expect(
    positions.count == 101 && positions.first == 0 && positions.last == 1
      && positions == positions.sorted())
  #expect(plan(score, 1).sharedPrefix == 3)
  #expect(plan(score, 1).feature == 3)
  #expect(plan(score, 2).rapid && plan(score, 2).enter < 0.07)
  #expect(Choreography.transfer(from: b, to: score.cues[2], at: 8_000_000) == nil)
  #expect(Choreography.transfer(from: score.cues[3], to: score.cues[4], at: 11_000_000) == nil)
}
@Test func shapingLimits() throws {
  let score = try Importer.read(
    "[00:00]星河入夢\n[00:04]قمر فوق الماء\n[00:08]🌈\n[00:10]round-round-round\n[00:14]"
      + String(repeating: "long ", count: 26), duration: 20_000_000)
  #expect(plan(score, 0).han && plan(score, 0).tokens.count == 4)
  #expect(score.cues.map { Choreography.eligible($0) } == [true, false, false, true, false])
  #expect(plan(score, 3).tokens.map(\.text) == ["round-", "round-", "round"])
}
@Test func vocalOnsetsTakePrecedence() throws {
  let s = try Importer.read("[00:00]<00:00>Sea <00:01.25>glass<00:04>", duration: 5_000_000)
  let p = plan(s, 0)
  #expect(p.tokens.last?.start == 1_250_000)
  #expect(s.pulse.strength(at: 1_310_000, in: s.cues[0]) > 0.99)
  #expect(s.pulse.strength(at: 850_000, in: s.cues[0]) < 0.02)
  #expect(s.pulse.period == nil)
  let regular = try Score(
    rows: (0..<22).map { Row(start: Micros($0) * 2_000_000, text: "Chime") }, duration: 44_000_000,
    identity: "Study")
  #expect(regular.pulse.period != nil)
  #expect(regular.pulse.strength(at: 1_060_000, in: regular.cues[0]) > 0.85)
  #expect(regular.pulse.strength(at: 2_060_000, in: regular.cues[0]) == 0)
  #expect(plan(regular, 1).variation == plan(regular, 3).variation)
  #expect(plan(regular, 1).hook)
}
@Test func sentimentAndThemeMoveTheType() throws {
  let s = try Importer.read("[00:00]Through this passage", duration: 4_000_000)
  let v = Choreography(
    cue: s.cues[0], line: s.reading.lines[0], section: .verse, seed: 1, theme: .water,
    sentiment: -0.8)
  #expect(v.gesture == .tide && v.response < plan(s, 0).response)
}

@Test func worldRangeAndMotionFamilies() throws {
  #expect(RoomMode.allCases.map(\.rawValue) == ["Gallery", "World", "Midnight"])
  for mode in RoomMode.allCases {
    #expect(mode.next != mode && mode.next.next != mode && mode.next.next.next == mode)
  }
  #expect(LyricWorld.allCases.count == 60)
  #expect(Set(LyricWorld.allCases.map(\.name)).count == 60)
  #expect(
    LyricWorld.allCases.filter { !$0.automatic }.map(\.name) == ["Sector Nine", "Last Broadcast"])
  #expect(LyricWorld(rawValue: -1) == nil && LyricWorld(rawValue: 60) == nil)
  let score = try Score(
    rows: (0..<84).map { Row(start: Micros($0) * 3_500_000, text: "Amber \($0) in the air") },
    duration: 300_000_000, identity: "Study")
  let joins = score.passages.joins
  #expect(joins.count == score.cues.count + 1)
  #expect(Set(joins).count >= 4)
  #expect(joins.filter { $0 == .ink }.count <= 12)
  #expect(
    joins == PassageScore(cues: score.cues, journey: score.journey, seed: Int(score.seed)).joins)
  #expect(
    joins != PassageScore(cues: score.cues, journey: score.journey, seed: Int(score.seed) + 1).joins
  )
}

@Test func turntableLeavesRoomForEveryVoice() throws {
  let s = try Score(
    rows: [
      Row(start: 5_000_000, end: 9_000_000, text: "A"),
      Row(start: 6_000_000, end: 7_000_000, text: "B", lane: "other"),
      Row(start: 17_000_000, end: 19_000_000, text: "C"),
      Row(start: 20_000_000, end: 21_000_000, text: "D"),
    ], duration: 29_000_000, identity: "Opening")
  #expect(s.interlude(at: 0) == 1)
  #expect(s.interlude(at: 4_610_000) == 0.5)
  #expect(s.interlude(at: 4_610_000, still: true) == 1)
  #expect(s.interlude(at: 5_000_000) == 0)
  #expect(s.interlude(at: 8_000_000) == 0)
  #expect(s.interlude(at: 11_000_000) == 1)
  #expect(s.interlude(at: 19_200_000) == 0)
  #expect(s.interlude(at: 27_000_000) == 1)
  #expect(s.interlude(at: 11_000_000) == 1)
}

@Test func bilingualSourcesRespectLatinWords() throws {
  let s = try Importer.read(
    "[00:00]再見 Melody 今晚\n[00:03]雨後Midnight在路上\n[00:07]海風穿過舊街", duration: 10_000_000)
  #expect(plan(s, 0).tokens.map(\.text) == ["再", "見", "Melody", "今", "晚"])
  #expect(!plan(s, 0).han)
  #expect(plan(s, 1).tokens.map(\.text) == ["雨", "後", "Midnight", "在", "路", "上"])
  #expect(plan(s, 2).han)
}

@Test func lightDoesNotBridgeRestsOrRapidCues() throws {
  let s = try Importer.read(
    "[00:00]Light in the window\n[00:04]The last train\n[00:08]Go\n[00:08.4]Listen\n[00:11]\n[00:15]On the platform",
    duration: 19_000_000)
  let transfer = Choreography.lightTransfer
  #expect(transfer(s.cues[0], s.cues[1], 3_605_000) == 0)
  #expect(transfer(s.cues[0], s.cues[1], 4_485_000) == 1)
  #expect(transfer(s.cues[0], s.cues[1], 3_999_999)! < transfer(s.cues[0], s.cues[1], 4_000_001)!)
  #expect(transfer(s.cues[1], s.cues[2], 8_000_000) == nil)
  #expect(transfer(s.cues[3], s.cues[4], 11_000_000) == nil)
}

@Test func sustainedSentenceHasRoomForAnArc() throws {
  let text = "The last few miles of open road still smell of summer rain and old pine"
  let score = try Importer.read("[00:00]" + text + "\n[00:06]" + text, duration: 7_400_000)
  #expect(text.count > 62)
  #expect(!plan(score, 0).rapid)
  #expect(plan(score, 0).enter > 0.9)
  #expect(plan(score, 1).rapid)
}

@Test func backingVoiceNeverStealsTheLead() throws {
  let score = try Importer.read(
    """
    [00:00]<00:00>Summer rain <00:01.05>(summer <00:02.30>rain)<00:03.60>
    [00:04]Bulan jatuh (terbang ke langit)
    [00:08]天空（再見）
    [00:12](Singing softly)
    [00:16]Still here (oh
    [00:20]Light(oh-oh) light (oh-oh)
    """, duration: 24_000_000)
  for i in score.cues.indices {
    let p = plan(score, i)
    #expect(!p.tokens[p.feature].backing)
    #expect(p.tokens.map(\.text).joined() == score.cues[i].text.filter { !$0.isWhitespace })
  }
  let timed = plan(score, 0)
  #expect(timed.tokens.map(\.backing) == [false, false, true, true])
  #expect(timed.tokens.last?.start == 2_300_000)
  #expect(plan(score, 1).tokens.filter(\.backing).count == 3)
  #expect(plan(score, 2).tokens.filter(\.backing).count == 4)
  #expect(plan(score, 3).tokens.allSatisfy { !$0.backing })
  #expect(plan(score, 4).tokens.allSatisfy { !$0.backing })
  #expect(plan(score, 5).tokens.filter { !$0.backing }.map(\.text) == ["Light", "light"])
}

@Test func foregroundNounsAndConnectedPassages() throws {
  let s = try Importer.read(
    "[00:00]Between your hands\n[00:04]Dalam pelukan\n[00:08]Toward the river", duration: 12_000_000
  )
  for (i, target) in ["hands", "pelukan", "river"].enumerated() {
    let p = plan(s, i)
    #expect(p.tokens[p.feature].text == target)
  }
  for seed in 1...40 {
    #expect(!PassageScore(cues: s.cues, journey: s.journey, seed: seed).joins.contains(.cut))
  }
}
