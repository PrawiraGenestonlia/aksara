import Foundation
import Testing

@testable import AksaraKit
@testable import AksaraServices

private let carDeviceList = """
  [
   {"id":"phone1","type":"Smartphone","name":"Phone","is_restricted":false,"is_private_session":false},
   {"id":"blocked","type":"Smartphone","name":"Other","is_restricted":true,"is_private_session":false},
   {"id":"car","type":"Automobile","name":"Vehicle","is_restricted":false,"is_private_session":false}
  ]
  """

private func carTrack(
  _ playing: Bool = true, id: String = "phone1", type: String = "Smartphone", deny: String = ""
) throws -> PlayingTrack {
  let body = """
    {"device":{"id":"\(id)","name":"Player","is_active":true,"is_private_session":false,"type":"\(type)"},
    "is_playing":\(playing),"progress_ms":1000,"actions":{"disallows":{"\(deny)":true}},
    "item":{"id":"id","name":"Night","type":"track","artists":[{"name":"Water"}],"duration_ms":120000}}
    """
  return try #require(PlayingTrack(body: Data(body.utf8), sent: 0, received: 0))
}

@Test func carPlayActionsFollowFreshState() throws {
  let playing = try carTrack()
  let paused = try carTrack(false)
  for (command, track, path, method) in [
    (CarPlayback.Action.previous, playing, "previous", "POST"), (.next, playing, "next", "POST"),
    (.toggle, playing, "pause", "PUT"), (.toggle, paused, "play", "PUT"),
  ] {
    let call = try CarPlayback.request(command, current: track, devices: [], selected: "")
    #expect(call.httpMethod == method)
    #expect(
      call.url?.absoluteString == "https://api.spotify.com/v1/me/player/\(path)?device_id=phone1")
  }
}

@Test func carPlayAvoidsOtherRooms() throws {
  let room = try carTrack(id: "home", type: "Speaker")
  let item = Release(room)
  for action in [CarPlayback.Action.toggle, .next, .previous, .preset(item)] {
    for selection in ["", "phone1", "car"] {
      #expect(throws: CarPlayback.Failure.otherOutput) {
        try CarPlayback.request(action, current: room, devices: [], selected: selection)
      }
    }
  }
  let vehicle = try carTrack(id: "car", type: "Automobile")
  let call = try CarPlayback.request(.next, current: vehicle, devices: [], selected: "car")
  #expect(call.url?.query == "device_id=car")
}

@Test func carPlayHonorsCommandRestrictions() throws {
  for (action, refusal) in [
    (CarPlayback.Action.next, "skipping_next"), (.toggle, "pausing"), (.previous, "skipping_prev"),
    (.preset(Release(try carTrack())), "interrupting_playback"),
  ] {
    let sample = try carTrack(deny: refusal)
    #expect(throws: CarPlayback.Failure.restricted) {
      try CarPlayback.request(action, current: sample, devices: [], selected: "")
    }
  }
}

@Test func carPlayIdleRoutesOnlyToUniqueEligiblePlayer() throws {
  let players = try JSONDecoder().decode([Endpoint].self, from: Data(carDeviceList.utf8))
  let resume = try CarPlayback.request(.toggle, current: nil, devices: players, selected: "")
  #expect(
    resume.url?.absoluteString == "https://api.spotify.com/v1/me/player/play?device_id=phone1")
  #expect(resume.httpBody == nil)
  #expect(throws: CarPlayback.Failure.multiplePlayers) {
    try CarPlayback.request(.toggle, current: nil, devices: players + players, selected: "")
  }
  for id in ["blocked", "missing"] {
    #expect(throws: CarPlayback.Failure.noPlayer) {
      try CarPlayback.request(.toggle, current: nil, devices: players, selected: id)
    }
  }
  #expect(throws: CarPlayback.Failure.nothingPlaying) {
    try CarPlayback.request(.next, current: nil, devices: players, selected: "")
  }
}

@Test func carPlayStartsPinnedAlbumsPlaylistsAndSongs() throws {
  let players = try JSONDecoder().decode([Endpoint].self, from: Data(carDeviceList.utf8))
  for shelf in Shelf.allCases {
    let record = Release(id: "example", name: "Test", detail: "Artist", cover: nil, shelf: shelf)
    let copy = try JSONDecoder().decode(Release.self, from: JSONEncoder().encode(record))
    #expect(copy == record)
    let start = try CarPlayback.request(
      .preset(copy), current: nil, devices: players, selected: "car")
    #expect(start.url?.query == "device_id=car")
    let payload = try #require(start.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
    if shelf == .songs {
      #expect(json["uris"] as? [String] == [record.uri])
    } else {
      #expect(json["context_uri"] as? String == record.uri)
    }
  }
}

@Test func startingADriveNeverTogglesAnActivePlayerOff() throws {
  let playing = try carTrack()
  let paused = try carTrack(false)
  let start = CarPlayback.Action.start(favorite: nil)
  #expect(throws: CarPlayback.Failure.alreadyPlaying) {
    try CarPlayback.request(start, current: playing, devices: [], selected: "")
  }
  let idle = try JSONDecoder().decode([Endpoint].self, from: Data(carDeviceList.utf8))
  for state: PlayingTrack? in [nil, paused] {
    let call = try CarPlayback.request(start, current: state, devices: idle, selected: "")
    #expect(
      call.url?.absoluteString == "https://api.spotify.com/v1/me/player/play?device_id=phone1")
    #expect(call.httpBody == nil)
  }
  let play = CarPlayback.Action.start(favorite: Release(playing))
  let request = try CarPlayback.request(play, current: playing, devices: [], selected: "")
  #expect(request.httpBody != nil)
  let speaker = try carTrack(id: "home", type: "Speaker")
  for action in [play, start] {
    #expect(throws: CarPlayback.Failure.otherOutput) {
      try CarPlayback.request(action, current: speaker, devices: [], selected: "")
    }
  }
}
