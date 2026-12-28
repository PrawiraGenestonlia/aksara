import AksaraKit
import AksaraServices
import Foundation
import Testing

@Test func playbackStatusOnly() {
  func response(_ type: String, playing: Bool = true, active: Bool = true, hidden: Bool = false)
    -> SessionStatus
  {
    let json = """
      {"device":{"is_active":\(active),"is_private_session":\(hidden),"type":"\(type)"},
       "item":{"name":"Unused"},"progress_ms":null,"is_playing":\(playing)}
      """
    return SessionStatus.response(code: 200, body: Data(json.utf8))
  }
  #expect(response("Smartphone") == .playing(phone: true))
  #expect(response("speaker", playing: false) == .paused(phone: false))
  #expect(response("computer") == .playing(phone: false))
  #expect(response("Smartphone", active: false) == .idle)
  #expect(response("smartphone", hidden: true) == .privateSession)
  #expect(SessionStatus.response(code: 204, body: Data()) == .idle)
  #expect(SessionStatus.response(code: 200, body: Data()) == .unavailable)
  #expect(SessionStatus.response(code: 401, body: Data()) == .reauthorize)
  #expect(SessionStatus.response(code: 403, body: Data()) == .forbidden)
  #expect(SessionStatus.response(code: 429, body: Data(), retryAfter: "73") == .limited(73))
  #expect(SessionStatus.response(code: 503, body: Data()) == .unavailable)
}

@Test func singleConsent() throws {
  let login = try #require(SessionLogin(client: String(repeating: "a", count: 32)))
  let url = try #require(login.url)
  let params = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
  #expect(
    params.filter { $0.name == "scope" }.map(\.value) == [
      SessionLogin.requiredScopes.joined(separator: " ")
    ])
  #expect(!url.absoluteString.contains(login.verifier))
  #expect(login.verifier.count == 43)
  #expect(login.state != SessionLogin(client: login.client)?.state)
  let good = SessionLogin.redirect + "?state=" + login.state + "&code=test"
  #expect(login.code(from: try #require(URL(string: good))) == "test")
  for bad in [
    good + "&code=other", good + "&state=other", good + "&error=access_denied",
    good.replacingOccurrences(of: "callback", with: "other"),
    good.replacingOccurrences(of: login.state, with: "wrong"),
  ] {
    let url = try #require(URL(string: bad))
    #expect(login.code(from: url) == nil)
  }
  #expect(SessionLogin(client: "") == nil)
}

@Test func browserCallbackVariants() throws {
  let login = try #require(SessionLogin(client: String(repeating: "a", count: 32)))
  let url = try #require(login.url)
  #expect(url.absoluteString.contains("redirect_uri=local-aksara-phone-spotify%3A%2F%2Fcallback"))
  let params = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
  #expect(params.first { $0.name == "redirect_uri" }?.value == SessionLogin.redirect)
  for path in ["", "/"] {
    for suffix in ["", "#", "#_=_"] {
      let url = try #require(
        URL(string: SessionLogin.redirect + path + "?code=a%2Bb%3D&state=" + login.state + suffix))
      #expect(login.result(from: url) == .success("a+b="))
    }
  }
}

@Test func errorAndReplayHandling() throws {
  let login = try #require(SessionLogin(client: String(repeating: "b", count: 32)))
  let root = SessionLogin.redirect
  let raw = root + "?state=" + login.state
  for (response, expected) in [
    ("access_denied", SessionLogin.Failure.declined), ("invalid_scope", .scope),
    ("invalid_client", .clientID), ("server_error", .unavailable), ("unexpected", .provider),
  ] {
    let url = try #require(URL(string: raw + "&error=" + response))
    #expect(login.result(from: url) == .failure(expected))
  }
  var attempt = LoginAttempt(login)
  for invalid in [
    root + "/wrong?state=" + login.state + "&code=x", raw + "&code=bad#access_token=bad",
    root + "?state=unused&code=x", raw + "&state=" + login.state + "&code=x",
    root.replacingOccurrences(of: "callback", with: "bad@callback") + "?state=" + login.state
      + "&code=x",
  ] {
    let url = try #require(URL(string: invalid))
    let result = attempt.consume(url)
    #expect(result == .failure(.state) || result == .failure(.destination))
    #expect(!attempt.consumed)
  }
  let valid = try #require(URL(string: raw + "&code=good"))
  let result = attempt.consume(valid)
  #expect(result == .success("good"))
  let replay = attempt.consume(valid)
  #expect(replay == nil)
}

@Test func spotifyToLibraryClock() throws {
  func sample(
    _ position: String = "1100", playing: Bool = true, hidden: Bool = false, type: String = "track",
    id: String = "private-id"
  ) -> PlayingTrack? {
    let json = """
      {"device":{"is_active":true,"is_private_session":\(hidden),"type":"Smartphone"},
       "item":{"id":"\(id)","name":"Night","type":"track","artists":[{"name":"Primary"},{"name":"Guest"}],
       "album":{"name":"Studio"},"duration_ms":201045},"currently_playing_type":"\(type)",
       "progress_ms":\(position),"is_playing":\(playing)}
      """
    let payload =
      type.isEmpty
      ? json.replacingOccurrences(of: #""currently_playing_type":"","#, with: "") : json
    return PlayingTrack(body: Data(payload.utf8), sent: 1_000_000, received: 1_200_000)
  }
  let track = try #require(sample())
  #expect(track.song.title == "Night" && track.song.artist == "Primary")
  #expect(track.song.album == "Studio" && track.song.duration == 201_045_000)
  #expect(track.position(at: 2_100_000) == 2_100_000)
  #expect(track.position(at: 8_100_000) == nil)
  #expect(sample("0", playing: false)?.position(at: 2_100_000) == 0)
  #expect(sample("90000")?.position(at: 2_100_000) == 91_000_000)
  #expect(sample("90000")?.song == track.song)
  #expect(sample(id: "next")?.song != track.song)
  #expect(sample(type: "")?.song == track.song)
  #expect(sample("null") == nil && sample("-1") == nil)
  #expect(
    sample(hidden: true) == nil && sample(type: "ad") == nil && sample(type: "episode") == nil)
}
