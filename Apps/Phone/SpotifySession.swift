import AksaraKit
import AuthenticationServices
import Security
import SwiftUI

private struct Grant: Codable {
  let client, refresh: String
  let controls: Bool?
  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.aksara.phone.spotify",
      kSecAttrAccount as String: "playback-state",
    ]
  }
  static func load() -> Grant? {
    var request = query
    request[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return try? JSONDecoder().decode(Grant.self, from: data)
  }
  func save() throws {
    var request = Self.query
    let values: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(self),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var code = SecItemUpdate(request as CFDictionary, values as CFDictionary)
    if code == errSecItemNotFound {
      request.merge(values) { _, new in new }
      code = SecItemAdd(request as CFDictionary, nil)
    }
    if code != errSecSuccess { throw SessionError.storage }
  }
  static func remove() -> Bool {
    let code = SecItemDelete(query as CFDictionary)
    return code == errSecSuccess || code == errSecItemNotFound
  }
}

private enum SessionError: Error {
  case denied, storage, temporary, invalidClient, invalidGrant, invalidScope
  case limited(Int)
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

private final class LoginWindow: NSObject, ASWebAuthenticationPresentationContextProviding {
  @MainActor func presentationAnchor(for session: ASWebAuthenticationSession)
    -> ASPresentationAnchor
  {
    UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
      ?? ASPresentationAnchor()
  }
}

/// Foreground-only observer. The optional lyric display stays on this iPhone.
@MainActor @Observable final class SpotifySession {
  private var grant = Grant.load()
  var canControl: Bool { grant?.controls == true }
  private var command: Task<Void, Never>?
  private(set) var sending = false
  var loginError: String?
  var feedback: String?
  private(set) var track: PlayingTrack?
  private(set) var lyricsEnabled = UserDefaults.standard.bool(forKey: "spotifyLyrics")
  func enableLyrics(_ enabled: Bool) {
    lyricsEnabled = enabled
    UserDefaults.standard.set(enabled, forKey: "spotifyLyrics")
    if !enabled { Task { await LyricsLibrary.shared.clear() } }
  }

  private var access: String?
  private var expires = Date.distantPast
  private var retryAt = Date.distantPast
  private var poll: Task<Void, Never>?
  private var exchange: Task<Void, Never>?
  private let window = LoginWindow()
  private var auth: ASWebAuthenticationSession?
  private var active = false
  private var loginID = UUID()
  private var pending: LoginAttempt?
  private var timeout: Task<Void, Never>?
  private var cancellation: Task<Void, Never>?
  private(set) var canCancel = false
  private let network: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 12
    config.timeoutIntervalForResource = 16
    return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }()
  private(set) var message = "Connect once to check playback on your Spotify account."
  private(set) var busy = false
  var connected: Bool { grant != nil }
  var savedClient: String {
    grant?.client ?? UserDefaults.standard.string(forKey: "spotifyClient")
      ?? Bundle.main.object(forInfoDictionaryKey: "AksaraSpotifyClientID") as? String ?? ""
  }

  func connect(_ client: String, browser: Bool = false) {
    guard !busy, let login = SessionLogin(client: client, controls: true), let url = login.url
    else {
      message = "Enter the public Client ID from your Spotify app."
      return
    }
    loginError = nil
    let id = UUID()
    loginID = id
    pending = LoginAttempt(login)
    busy = true
    canCancel = true
    message = "Waiting for Spotify…"
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(300))
      guard !Task.isCancelled, self?.loginID == id else { return }
      self?.endLogin("The sign-in link expired. Please sign in again.")
    }
    if browser {
      // Use a conventional app URL callback when the system sheet loses the return.
      UIApplication.shared.open(url) { [weak self] opened in
        guard !opened, self?.loginID == id, self?.pending != nil else { return }
        self?.endLogin("The browser couldn’t open. Try Sign in with Spotify.")
      }
      return
    }
    let session = ASWebAuthenticationSession(url: url, callback: .customScheme(SessionLogin.scheme))
    { [weak self] url, error in
      let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
      Task { @MainActor in
        guard let self, self.loginID == id, self.pending != nil else { return }
        self.auth = nil
        if let url {
          self.receive(url, fromSheet: true)
        } else {
          // iOS can close the sheet just before delivering the app URL.
          self.cancellation = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, self.loginID == id, self.pending != nil else { return }
            self.endLogin(
              cancelled
                ? "The sign-in window closed without a reply. Try Sign in through browser."
                : "iOS couldn’t complete the sign-in sheet. Try Sign in through browser.")
          }
        }
      }
    }
    session.presentationContextProvider = window
    auth = session
    if !session.start() {
      endLogin("iOS couldn’t open Spotify sign-in. Try Sign in through browser.")
    }
  }

  private func clearPending() {
    pending = nil
    timeout?.cancel()
    cancellation?.cancel()
    auth?.cancel()
    auth = nil
    canCancel = false
  }

  func endLogin(_ explanation: String = "Sign-in stopped.") {
    loginID = UUID()
    clearPending()
    busy = false
    if connected { loginError = explanation }
    message = explanation
    if active && connected { observe() }
  }

  func receive(_ url: URL, fromSheet: Bool = false) {
    guard let login = pending?.login, let outcome = pending?.consume(url) else { return }
    switch outcome {
    case .failure(let reason):
      if !fromSheet && (reason == .state || reason == .destination) {
        // Ignore unrelated URLs without interrupting a valid pending login.
        return
      }
      let explanation: String =
        switch reason {
        case .state: "Spotify’s reply didn’t match this sign-in. Close older tabs and try again."
        case .destination:
          "The browser returned an unexpected address. Try Sign in through browser."
        case .malformed: "Spotify returned an incomplete reply. Please try again."
        case .declined:
          "Spotify denied access (access_denied). Use the developer account or add the listening account under User Management, then approve access."
        case .scope:
          "Spotify rejected the playback permissions (invalid_scope). Check App scopes in the dashboard."
        case .clientID: "Spotify rejected this application. Check its public Client ID."
        case .unavailable: "Spotify is temporarily unavailable. Try again later."
        case .provider:
          "Spotify returned an authorization error. Check your account in User Management."
        }
      endLogin(explanation)
    case .success(let code):
      let id = loginID
      clearPending()
      message = "Finishing sign-in…"
      exchange = Task {
        defer {
          if loginID == id {
            busy = false
            if active && connected { observe() }
          }
        }
        do {
          poll?.cancel()
          try await token(
            client: login.client,
            fields: [
              "grant_type": "authorization_code", "code": code,
              "redirect_uri": SessionLogin.redirect, "code_verifier": login.verifier,
            ])
          try Task.checkCancellation()
          guard loginID == id else { return }
          UserDefaults.standard.set(login.client, forKey: "spotifyClient")
          message = "Connected"
        } catch {
          guard !Task.isCancelled, loginID == id else { return }
          switch error {
          case SessionError.invalidClient: message = "Spotify didn’t recognize this Client ID."
          case SessionError.invalidScope: message = "Spotify didn’t grant playback-state access."
          case SessionError.invalidGrant:
            message = "The sign-in code expired or was used. Start a new sign-in."
          case SessionError.storage:
            message = "iPhone couldn’t store the connection in Keychain. Unlock and try again."
          case SessionError.limited(let seconds):
            message = "Spotify is rate limiting sign-ins. Retry in \(seconds) seconds."
          case SessionError.denied:
            message =
              "Spotify rejected the token request. Check User Management and the redirect URI."
          case is URLError:
            message = "Couldn’t reach Spotify’s token service. Check your connection."
          default: message = "Spotify’s token service didn’t finish sign-in. Please retry."
          }
          if connected { loginError = message }
        }
      }
    }
  }

  func disconnect() {
    loginID = UUID()
    clearPending()
    exchange?.cancel()
    poll?.cancel()
    command?.cancel()
    track = nil
    feedback = nil
    loginError = nil
    grant = nil
    enableLyrics(false)
    access = nil
    busy = false
    UserDefaults.standard.removeObject(forKey: "spotifyClient")
    message =
      Grant.remove()
      ? "Disconnected from Spotify." : "Couldn’t clear Keychain. Retry disconnecting."
  }
  func setActive(_ value: Bool) {
    active = value
    poll?.cancel()
    poll = nil
    if !value {
      command?.cancel()
      track = nil
      if connected { message = "Checks paused" }
      return
    }
    if connected && !busy && !sending { observe() }
  }
  private func token(client: String, fields: [String: String]) async throws {
    struct Reply: Decodable {
      let access_token: String
      let expires_in: Int
      let refresh_token, scope: String?
    }
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    let values = fields.merging(["client_id": client]) { _, v in v }
    let body = values.map { key, value in
      key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined(separator: "&")
    var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
    request.httpMethod = "POST"
    request.httpBody = Data(body.utf8)
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    let (data, response) = try await network.data(for: request)
    try Task.checkCancellation()
    guard let http = response as? HTTPURLResponse else { throw SessionError.temporary }
    if http.statusCode == 429 {
      throw SessionError.limited(Int(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60)
    }
    if [400, 401, 403].contains(http.statusCode) {
      struct Rejection: Decodable { let error: String }
      guard fields["grant_type"] == "authorization_code", data.count <= 65536 else {
        throw SessionError.denied
      }
      switch (try? JSONDecoder().decode(Rejection.self, from: data))?.error {
      case "invalid_grant": throw SessionError.invalidGrant
      case "invalid_client": throw SessionError.invalidClient
      case "invalid_scope": throw SessionError.invalidScope
      default: throw SessionError.denied
      }
    }
    guard http.statusCode == 200, data.count < 65536 else { throw SessionError.temporary }
    let reply = try JSONDecoder().decode(Reply.self, from: data)
    if let granted = reply.scope,
      !granted.split(separator: " ").contains(Substring(SessionLogin.scope))
    {
      if fields["grant_type"] == "authorization_code" { throw SessionError.invalidScope }
      throw SessionError.denied
    }
    guard !reply.access_token.isEmpty, reply.expires_in > 0,
      let refresh = reply.refresh_token ?? fields["refresh_token"], !refresh.isEmpty
    else { throw SessionError.denied }
    let controls =
      reply.scope.map { $0.split(separator: " ").contains(Substring(SessionLogin.controlScope)) }
      ?? (fields["grant_type"] == "refresh_token" ? canControl : false)
    if fields["grant_type"] == "authorization_code" && !controls { throw SessionError.invalidScope }
    try Task.checkCancellation()
    let next = Grant(client: client, refresh: refresh, controls: controls)
    if grant?.refresh != refresh || grant?.client != client || grant?.controls != controls {
      try next.save()
    }
    grant = next
    access = reply.access_token
    expires = Date().addingTimeInterval(Double(reply.expires_in) - 60)
  }
  func send(_ action: PlaybackCommand, song: Recording) {
    guard active, !sending, !busy, let track, track.song == song, let grant else { return }
    guard canControl else {
      feedback = "Enable Spotify controls in Settings first."
      return
    }
    guard let request = action.request(for: track) else {
      feedback = "Spotify has disabled this control on the current device."
      return
    }
    guard retryAt <= Date(), track.position(at: uptime()) != nil else {
      feedback = "Waiting for an updated Spotify session."
      return
    }
    sending = true
    poll?.cancel()
    command = Task {
      defer {
        sending = false
        if active && connected && !busy { observe() }
      }
      do {
        if access == nil || Date() >= expires {
          try await token(
            client: grant.client,
            fields: ["grant_type": "refresh_token", "refresh_token": grant.refresh])
        }
        try Task.checkCancellation()
        guard let access, canControl, self.track?.song == song else { throw SessionError.denied }
        var outbound = request
        outbound.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
        let (_, response) = try await network.data(for: outbound)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw SessionError.temporary }
        switch http.statusCode {
        case 200...299:
          // Spotify accepts the command before the player reports the new state.
          try await Task.sleep(for: .milliseconds(300))
        case 401:
          self.access = nil
          feedback = "Refreshing Spotify. Please try again."
        case 403: feedback = "Spotify requires Premium and an unrestricted playback device."
        case 404: feedback = "Start a song on an active Spotify device first."
        case 429:
          throw SessionError.limited(Int(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60)
        default: feedback = "Spotify couldn’t apply this change."
        }
      } catch SessionError.limited(let seconds) {
        retryAt = Date().addingTimeInterval(Double(max(1, seconds)))
        feedback = "Spotify requested a pause. Try again later."
      } catch {
        if !Task.isCancelled {
          feedback = "Couldn’t confirm the change. Check Spotify and try again."
        }
      }
    }
  }

  private func check() async throws -> SessionStatus {
    guard let grant else { throw SessionError.denied }
    for attempt in 0...1 {
      if access == nil || Date() >= expires {
        try await token(
          client: grant.client,
          fields: [
            "grant_type": "refresh_token", "refresh_token": self.grant?.refresh ?? grant.refresh,
          ])
      }
      try Task.checkCancellation()
      guard let access else { throw SessionError.denied }
      var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!)
      request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
      let sent = uptime()
      let (body, response) = try await network.data(for: request)
      let received = uptime()
      try Task.checkCancellation()
      guard let http = response as? HTTPURLResponse else { throw SessionError.temporary }
      let status = SessionStatus.response(
        code: http.statusCode, body: body, retryAfter: http.value(forHTTPHeaderField: "Retry-After")
      )
      track =
        http.statusCode == 200
        ? PlayingTrack(body: body, sent: sent, received: received) : nil
      if status != .reauthorize || attempt == 1 { return status }
      self.access = nil
    }
    throw SessionError.denied
  }
  private func observe() {
    poll?.cancel()
    poll = Task {
      var backoff = 5
      if track == nil && !busy { message = "Checking Spotify…" }
      while !Task.isCancelled && active && connected {
        if retryAt > Date() {
          message = "Spotify requested a pause. Retrying automatically."
          try? await Task.sleep(for: .seconds(min(retryAt.timeIntervalSinceNow, 3600)))
          continue
        }
        let status: SessionStatus
        do { status = try await check() } catch SessionError.denied {
          status = .reauthorize
        } catch SessionError.limited(let seconds) { status = .limited(seconds) } catch SessionError
          .storage
        { status = .reauthorize } catch { status = .unavailable }
        guard !Task.isCancelled else { return }
        var delay = track == nil ? 5 : 2
        switch status {
        case .playing, .paused: break
        default: track = nil
        }
        switch status {
        case .idle: message = "No active Spotify session"
        case .privateSession:
          message = "Private session"
          delay = 30
        case .playing(let phone):
          message = phone ? "Playing on a phone" : "Playing on another device"
        case .paused(let phone): message = phone ? "Paused on a phone" : "Paused on another device"
        case .unavailable:
          message = "Spotify unavailable. Retrying automatically."
          delay = backoff
          backoff = min(backoff * 2, 120)
        case .reauthorize:
          disconnect()
          message = "Please sign in to Spotify again."
          return
        case .forbidden:
          message = "Access denied. Check your Spotify app and account permissions."
          return
        case .limited(let seconds):
          retryAt = Date().addingTimeInterval(Double(max(1, seconds)))
          continue
        }
        if status != .unavailable { backoff = 5 }
        try? await Task.sleep(for: .seconds(delay))
      }
    }
  }
}

#if DEBUG && targetEnvironment(simulator)
  extension SpotifySession {
    func previewLyrics() {
      lyricsEnabled = true
      let json = """
        {"device":{"is_active":true,"is_private_session":false,"type":"Smartphone","name":"iPhone"},
         "item":{"name":"Yellow","type":"track","artists":[{"name":"Coldplay"}],
         "album":{"name":"Parachutes"},"duration_ms":266773},"currently_playing_type":"track",
         "progress_ms":48000,"is_playing":true}
        """
      let time = uptime()
      track = PlayingTrack(body: Data(json.utf8), sent: time, received: time)
    }
  }
#endif
