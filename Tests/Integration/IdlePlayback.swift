// Compiled in the same file as the session by Tools/idle-test.sh.
// No app restarts, public network, keychain entries or Spotify client required.
func uptime() -> Micros { Micros(ProcessInfo.processInfo.systemUptime * 1_000_000) }

@MainActor final class PlaybackReplies {
  var calls: [URLRequest] = []
  var players = [("mac", "Computer")]
  var active: String?
  var failOnce = false
  var delayed = false
  var song = "old"
  var idleCode = 204
  var paused = false
  func data(for request: URLRequest) async throws -> (Data, URLResponse) {
    try Task.checkCancellation()
    calls.append(request)
    let url = request.url!
    precondition(url.host == "api.spotify.com")
    var code = 200
    var body = ""
    switch (request.httpMethod, url.path) {
    case ("GET", "/v1/me/player/devices"):
      let list = players.map { id, kind in
        #"{"id":"\#(id)","name":"\#(id)","type":"\#(kind)","is_restricted":false,"is_private_session":false}"#
      }.joined(separator: ",")
      body = #"{"devices":[\#(list)]}"#
    case ("GET", "/v1/me/player"):
      if delayed {
        delayed = false
        code = 204
      } else if let active {
        body =
          #"{"device":{"id":"\#(active)","type":"Computer","name":"\#(active)","is_private_session":false,"is_active":true},"item":{"id":"\#(song)","type":"track","name":"\#(song)","artists":[{"name":"Artist"}],"duration_ms":180000},"progress_ms":2000,"is_playing":\#(!paused)}"#
      } else {
        code = idleCode
        if code == 200 { body = #"{"is_playing":false,"device":null,"item":null}"# }
      }
    case ("PUT", "/v1/me/player/play"):
      if failOnce {
        code = 404
        failOnce = false
      } else {
        active =
          URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
            $0.name == "device_id"
          })?.value
        precondition(active != nil)
        code = 204
        if request.httpBody != nil { song = "new" }
        paused = false
        delayed = true
      }
    default: preconditionFailure("Unexpected endpoint")
    }
    return (
      Data(body.utf8),
      HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
    )
  }
}

// Never address the user's Spotify process from a test. The first read
// simulates denied Automation access, then a retry with an idle player.
@MainActor final class DesktopReplies {
  var reads = 0
  func read(previous: PlayingTrack?) async throws -> PlayingTrack? {
    reads += 1
    if reads == 1 { throw DesktopSpotify.Failure.denied }
    return nil
  }
}

extension SpotifySession {
  static func isolated() -> SpotifySession {
    let s = SpotifySession()
    s.grant = Grant(client: "fixture", refresh: "", controls: true, library: true)
    s.pinned = ""
    s.access = "fixture"
    s.expires = .distantFuture
    s.active = true
    return s
  }
}

@main struct IdlePlayback {
  @MainActor static func waitFor(_ success: () -> Bool) async throws {
    for _ in 0..<200 {
      if success() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw NSError(domain: "Timed out waiting for playback", code: 1)
  }
  @MainActor static func main() async throws {
    let gallery = SpotifySession()
    gallery.setActive(true)
    precondition(!gallery.connected && gallery.desktopFixture.reads == 0)
    gallery.connect("")
    precondition(!gallery.busy && gallery.loginError != nil)
    gallery.startReadingDesktop()
    precondition(gallery.readingDesktop && gallery.connected && gallery.loginError == nil)
    precondition(!gallery.hasLibrary && !gallery.canControl)
    try await waitFor { gallery.needsAutomation }
    gallery.retryDesktop()
    try await waitFor { gallery.desktopFixture.reads == 2 }
    precondition(!gallery.needsAutomation && gallery.track == nil && gallery.network.calls.isEmpty)
    gallery.stopReadingDesktop()
    precondition(!gallery.readingDesktop && !gallery.connected && !gallery.needsAutomation)
    gallery.endLogin("Window closed")
    precondition(gallery.loginError == "Window closed")
    gallery.setActive(false)
    let connected = SpotifySession.isolated()
    connected.startReadingDesktop()
    precondition(!connected.readingDesktop && connected.hasLibrary && connected.canControl)
    precondition(connected.desktopFixture.reads == 0)
    connected.setActive(false)
    print("Passed Live Gallery, denied access, retry, exit, and account isolation")

    let item = try LibraryPage(
      data: Data(#"{"items":[{"item":{"id":"new","type":"track","name":"New"}}],"offset":0}"#.utf8),
      shelf: .songs, parent: nil
    ).entries[0]
    for scenario in [
      "idle 204", "idle 200", "choose remote", "open player and retry", "player disappeared",
      "paused remote",
    ] {
      let player = SpotifySession.isolated()
      let replies = player.network
      switch scenario {
      case "idle 200": replies.idleCode = 200
      case "choose remote": replies.players = [("room", "Speaker"), ("den", "Speaker")]
      case "open player and retry": replies.players = []
      case "player disappeared": replies.failOnce = true
      case "paused remote":
        replies.active = "room"
        replies.paused = true
      default: break
      }
      player.play(item)
      let picker = ["choose remote", "player disappeared", "open player and retry"].contains(
        scenario)
      if picker {
        try await waitFor { player.choosingOutput && !player.sending }
        precondition(player.pendingPick?.entry == item && player.feedback == nil)
        replies.players = [("room", "Speaker")]
        try await player.discover()
        let pending = player.pendingPick!
        player.closeOutputs()
        player.play(pending.entry, parent: pending.parent, device: player.devices.first!.id)
      }
      try await waitFor { player.started == 1 }
      precondition(player.track == nil)
      try await waitFor { player.track?.song.id == "new" && !player.sending }
      precondition(
        player.track?.deviceID == (picker || scenario == "paused remote" ? "room" : "mac"))
      let put = replies.calls.last(where: { $0.httpMethod == "PUT" })!
      let body = try JSONDecoder().decode([String: [String]].self, from: put.httpBody!)
      precondition(body["uris"] == ["spotify:track:new"])
      precondition(player.feedback == nil && !player.changing)
      player.setActive(false)
      print("Passed \(scenario)")
    }
  }
}
