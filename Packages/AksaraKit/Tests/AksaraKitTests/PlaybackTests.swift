import Foundation
import Testing

@testable import AksaraKit
@testable import AksaraServices

private func playingFixture(restricted: Bool = false, blocked: String = "") throws -> PlayingTrack {
  let state = """
    {"device":{"id":"device42","name":"Studio","is_active":true,"is_private_session":false,"type":"Smartphone","is_restricted":\(restricted)},
     "item":{"type":"track","name":"Example","artists":[{"name":"A"},{"name":"B"}],
     "album":{"name":"LP","images":[{"url":"http://bad.example/x"},{"url":"https://i.scdn.co/image/demo"}]},
     "duration_ms":321000},"progress_ms":1200,"is_playing":true,"repeat_state":"context",
     "shuffle_state":true,"actions":{"disallows":{"\(blocked)":true}}}
    """
  return try #require(PlayingTrack(body: Data(state.utf8), sent: 0, received: 100_000))
}

@Test func playerCommands() throws {
  let item = try playingFixture()
  #expect(item.cover?.absoluteString == "https://i.scdn.co/image/demo")
  #expect(item.artists == "A, B" && item.song.artist == "A")
  #expect(item.device == "Studio" && item.shuffle && item.repeatMode.next == .track)
  for (action, method, path) in [
    (PlaybackCommand.pause, "PUT", "pause"), (.play, "PUT", "play"), (.next, "POST", "next"),
    (.previous, "POST", "previous"), (.seek(18_320_499), "PUT", "seek?position_ms=18320"),
    (.seek(-10), "PUT", "seek?position_ms=0"),
    (.seek(321_000_000), "PUT", "seek?position_ms=320999"),
    (.shuffle(false), "PUT", "shuffle?state=false"),
    (.repeatMode(.context), "PUT", "repeat?state=context"),
  ] {
    let request = try #require(action.request(for: item))
    let separator = path.contains("?") ? "&" : "?"
    #expect(request.httpMethod == method)
    #expect(
      request.url?.absoluteString == "https://api.spotify.com/v1/me/player/" + path + separator
        + "device_id=device42")
  }
}

@Test func respectsDeviceLimits() throws {
  let locked = try playingFixture(restricted: true)
  let partial = try playingFixture(blocked: "skipping_next")
  #expect(PlaybackCommand.play.request(for: locked) == nil)
  #expect(PlaybackCommand.next.request(for: partial) == nil)
  #expect(PlaybackCommand.previous.request(for: partial) != nil)
}
@Test func requestControlScope() throws {
  let login = try #require(SessionLogin(client: String(repeating: "b", count: 32)))
  let url = try #require(login.url)
  let fields = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
  #expect(
    fields.first(where: { $0.name == "scope" })?.value
      == "user-read-playback-state user-modify-playback-state playlist-read-private playlist-read-collaborative user-library-read"
  )
}

@Test func accountPlaybackSurvivesRemoteOutputs() throws {
  for type in ["Speaker", "Computer", "Smartphone", "TV", "Unknown"] {
    let body = """
      {"device":{"id":null,"name":" ","is_active":true,"is_private_session":false,"type":"\(type)"},
      "item":{"type":"track","name":"Rain","artists":[{"name":"Rose"}],"duration_ms":321000},
      "progress_ms":12345,"is_playing":true}
      """
    let output = try #require(PlayingTrack(body: Data(body.utf8), sent: 0, received: 0))
    #expect(output.position(at: 500_000) == 12_845_000)
    #expect(!output.device.isEmpty && output.outputLabel.hasPrefix("Playing on a "))
    #expect(!output.canStartItem && !output.allows(.next))
  }
  let locked = try playingFixture(restricted: true)
  #expect(locked.outputLabel == "Playing on Studio" && !locked.canStartItem)
  #expect(locked.position(at: 550_000) == 1_700_000)
  let blocked = try playingFixture(blocked: "interrupting_playback")
  #expect(!blocked.canStartItem && blocked.allows(.pause))
}

@Test func speakerTransfersAndPollingJitter() throws {
  func snapshot(
    _ id: String, _ ms: Int, at now: Micros, previous: PlayingTrack? = nil, playing: Bool = true
  ) throws -> PlayingTrack {
    let json = """
      {"device":{"id":"\(id)","name":" \(id)  ","is_active":true,"is_private_session":false,"type":"Speaker"},
      "item":{"type":"track","name":"Rain","artists":[{"name":"Rose"}],"duration_ms":321000},
      "progress_ms":\(ms),"is_playing":\(playing)}
      """
    return try #require(
      PlayingTrack(body: Data(json.utf8), sent: now, received: now, previous: previous))
  }
  let first = try snapshot("Loft", 1000, at: 0)
  let second = try snapshot("Loft", 2900, at: 2_000_000, previous: first)
  #expect(second.position(at: 2_000_000) == first.position(at: 2_000_000))
  #expect(second.position(at: 3_400_000) == 4_300_000)
  let handoff = try snapshot("Kitchen", 5000, at: 4_000_000, previous: second)
  #expect(handoff.position(at: 4_000_000) == 5_000_000)
  #expect(handoff.song == first.song && handoff.outputLabel == "Playing on Kitchen")
  #expect(PlaybackCommand.pause.request(for: handoff)?.url?.query == "device_id=Kitchen")
  let seek = try snapshot("Kitchen", 21500, at: 6_000_000, previous: handoff)
  #expect(seek.position(at: 6_000_000) == 21_500_000)
  let paused = try snapshot("Kitchen", 23400, at: 8_000_000, previous: seek, playing: false)
  #expect(paused.position(at: 9_000_000) == 23_400_000 && paused.outputLabel == "Paused on Kitchen")
}
