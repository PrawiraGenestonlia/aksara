import AksaraKit
import AksaraServices
import AuthenticationServices
import Security
import SwiftUI

private struct Grant: Codable {
  let client, refresh: String
  let controls: Bool?
  let library: Bool?
  var driveWhileLocked: Bool?
  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "local.aksara.phone")
        + ".spotify",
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
      kSecAttrAccessible as String: driveWhileLocked == true
        ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        : kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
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

#if !os(tvOS)
  private final class LoginWindow: NSObject, ASWebAuthenticationPresentationContextProviding {
    @MainActor func presentationAnchor(for session: ASWebAuthenticationSession)
      -> ASPresentationAnchor
    {
      #if os(macOS)
        // Sign-in can start inside a dismissing popover. Anchor to the
        // persistent viewer so the authentication sheet survives dismissal.
        let app = NSApplication.shared
        return app.mainWindow ?? app.keyWindow?.sheetParent
          ?? app.windows.first(where: { $0.isVisible && $0.canBecomeMain })
          ?? app.keyWindow ?? ASPresentationAnchor()
      #else
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
          ?? ASPresentationAnchor()
      #endif
    }
  }

#endif

/// Each installation owns its grant, idle output preference and polling lifetime.
@MainActor @Observable final class SpotifySession {
  private var grant = Grant.load()
  #if os(iOS)
    static let phone = SpotifySession()
    private(set) var car = CarProfile.load()
  #endif
  var hasLibrary: Bool { grant?.library == true }
  private(set) var devices: [Endpoint] = []
  struct Selection {
    let entry: Release
    let parent: Release?
  }
  private(set) var pendingPick: Selection?
  private(set) var choosingOutput = false
  func showOutputs(for selection: Selection? = nil) {
    pendingPick = selection
    choosingOutput = true
  }
  func closeOutputs() {
    choosingOutput = false
    pendingPick = nil
  }
  private var discoveryID = UUID()
  private(set) var pinned = UserDefaults.standard.string(forKey: "pinnedDevice") ?? ""
  private var refreshTask: Task<Void, Error>?
  private var refreshID = UUID()
  private(set) var started: Int = 0
  var canControl: Bool { grant?.controls == true }
  private var command: Task<Void, Never>?
  private(set) var sending = false
  // At most one further press, scoped to this output and this handoff.
  private(set) var queuedSkip: PlaybackCommand?
  private var queueExpires: Micros = 0
  private var queuedOutput: String?
  private func resumeQueue() {
    guard let command = queuedSkip, !changing, !sending else { return }
    queuedSkip = nil
    guard let track, track.deviceID == queuedOutput, uptime() < queueExpires,
      track.allows(command), feedback == nil
    else { return }
    send(command, song: track.song)
  }
  var loginError: String?
  var feedback: String?
  private(set) var checking = true
  private(set) var sequence = PlaybackSequence()
  var track: PlayingTrack? { sequence.track }
  var changing: Bool { sequence.waiting || sequence.interrupted }
  private(set) var recent: [Release] = []
  #if os(macOS)
    private var surfaces = Set<String>()
    private(set) var readingDesktop = false
    private(set) var needsAutomation = false
    // A separate, explicitly selected, read-only source. Never start an
    // Automation request on launch or when Web API playback is private.
    func startReadingDesktop() {
      guard !connected, !busy else { return }
      loginError = nil
      needsAutomation = false
      readingDesktop = true
      checking = false
      message = "Checking Spotify on this Mac…"
      if active { observe() }
    }
    func stopReadingDesktop() {
      guard readingDesktop else { return }
      readingDesktop = false
      needsAutomation = false
      poll?.cancel()
      poll = nil
      sequence = PlaybackSequence()
      checking = true
      message = "Connect once to check playback on your Spotify account."
      Task { await LyricsLibrary.shared.clear() }
    }
    func retryDesktop() {
      guard readingDesktop, needsAutomation else { return }
      message = "Checking Spotify on this Mac…"
      if active { observe() }
    }
    private func observeDesktop() {
      needsAutomation = false
      let reader = DesktopSpotify()
      poll = Task { [weak self] in
        while !Task.isCancelled, let self, self.active, self.readingDesktop {
          let sent = uptime()
          do {
            let sample = try await reader.read(previous: self.sequence.snapshot)
            guard !Task.isCancelled, self.readingDesktop else { return }
            self.checking = false
            if let sample {
              self.sequence.accept(sample, sent: sent, now: uptime())
              self.message = sample.outputLabel
            } else {
              if self.sequence.snapshot != nil { self.sequence = PlaybackSequence() }
              self.message = "Play a song in Spotify on this Mac."
            }
          } catch {
            guard !Task.isCancelled, self.readingDesktop else { return }
            self.checking = false
            if self.sequence.snapshot != nil { self.sequence = PlaybackSequence() }
            switch error {
            case DesktopSpotify.Failure.denied:
              self.needsAutomation = true
              self.message = "Allow Aksara to read Spotify in System Settings → Privacy & Security → Automation, then try again."
              return
            case DesktopSpotify.Failure.notRunning:
              self.message = "Open Spotify on this Mac and play a song."
            default:
              self.message = "Can’t read Spotify right now. Trying again…"
            }
          }
          try? await Task.sleep(for: .seconds(1))
        }
      }
    }
    func visible(_ id: String, _ shown: Bool) {
      #if REHEARSAL
        return
      #else
        if shown { surfaces.insert(id) } else { surfaces.remove(id) }
        if active != !surfaces.isEmpty { setActive(!surfaces.isEmpty) }
      #endif
    }
  #else
    var readingDesktop: Bool { false }
  #endif
  private(set) var lyricsEnabled = UserDefaults.standard.object(forKey: "spotifyLyrics") as? Bool ?? true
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
  #if !os(tvOS)
    private let window = LoginWindow()
  #endif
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
  private(set) var completedSignIn: UUID?
  private(set) var busy = false
  var connected: Bool { grant != nil || readingDesktop }
  var savedClient: String {
    grant?.client ?? UserDefaults.standard.string(forKey: "spotifyClient")
      ?? Bundle.main.object(forInfoDictionaryKey: "AksaraSpotifyClientID") as? String ?? ""
  }

  func connect(_ client: String, browser: Bool = false) {
    guard !readingDesktop, !busy else { return }
    guard let login = SessionLogin(client: client), let url = login.url
    else {
      #if os(macOS)
        message = "Spotify sign-in isn’t configured for this build. You can still use Live Gallery."
      #else
        message = "Spotify sign-in isn’t configured for this build. You can still enter the exhibition."
      #endif
      loginError = message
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
    #if os(macOS)
      if browser {
        // A standalone browser uses Launch Services, unlike the system sheet.
        // Don't send someone through sign-in if a stray copy will get the reply.
        guard let callback = URL(string: SessionLogin.redirect),
          let handler = NSWorkspace.shared.urlForApplication(toOpen: callback),
          handler.resolvingSymlinksInPath().standardizedFileURL
            == Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL
        else {
          endLogin("This copy can’t receive Spotify’s browser reply. Use Sign in to Spotify in the installed Aksara app.")
          return
        }
        if !NSWorkspace.shared.open(url) {
          endLogin("The browser couldn’t open. Try Sign in to Spotify.")
        }
        return
      }
    #elseif os(iOS)
      if browser {
        // Use a conventional app URL callback when the system sheet loses the return.
        UIApplication.shared.open(url) { [weak self] opened in
          guard !opened, self?.loginID == id, self?.pending != nil else { return }
          self?.endLogin("The browser couldn’t open. Try Sign in with Spotify.")
        }
        return
      }
    #endif
    let completion = WebLoginCallback.make { [weak self] url, cancelled in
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
              ? "The sign-in window closed. Please try again."
              : "Couldn’t complete Spotify sign-in. Try again.")
        }
      }
    }
    let session = ASWebAuthenticationSession(
      url: url, callback: .customScheme(SessionLogin.scheme), completionHandler: completion)
    #if !os(tvOS)
      session.presentationContextProvider = window
    #endif
    auth = session
    if !session.start() {
      endLogin("Couldn’t open Spotify sign-in.")
    }
  }

  private func clearPending() {
    pending = nil
    timeout?.cancel()
    cancellation?.cancel()
    #if !os(tvOS)
      auth?.cancel()
    #endif
    auth = nil
    canCancel = false
  }

  func endLogin(_ explanation: String = "Sign-in stopped.") {
    loginID = UUID()
    clearPending()
    busy = false
    loginError = explanation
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
          refreshTask?.cancel()
          refreshTask = nil
          try await token(
            client: login.client,
            fields: [
              "grant_type": "authorization_code", "code": code,
              "redirect_uri": SessionLogin.redirect, "code_verifier": login.verifier,
            ])
          try Task.checkCancellation()
          guard loginID == id else { return }
          UserDefaults.standard.set(login.client, forKey: "spotifyClient")
          completedSignIn = id
          message = "Connected"
        } catch {
          guard !Task.isCancelled, loginID == id else { return }
          switch error {
          case SessionError.invalidClient: message = "Spotify didn’t recognize this Client ID."
          case SessionError.invalidScope: message = "Spotify didn’t grant playback-state access."
          case SessionError.invalidGrant:
            message = "The sign-in code expired or was used. Start a new sign-in."
          case SessionError.storage:
            message = "Couldn’t store the connection in Keychain. Unlock and try again."
          case SessionError.limited(let seconds):
            message = "Spotify is rate limiting sign-ins. Retry in \(seconds) seconds."
          case SessionError.denied:
            message =
              "Spotify rejected the token request. Check User Management and the redirect URI."
          case is URLError:
            message = "Couldn’t reach Spotify’s token service. Check your connection."
          default: message = "Spotify’s token service didn’t finish sign-in. Please retry."
          }
          loginError = message
        }
      }
    }
  }

  func disconnect() {
    #if os(macOS)
      if readingDesktop { stopReadingDesktop(); return }
    #endif
    queuedSkip = nil
    loginID = UUID()
    clearPending()
    exchange?.cancel()
    poll?.cancel()
    command?.cancel()
    refreshTask?.cancel()
    refreshTask = nil
    discoveryID = UUID()
    devices = []
    closeOutputs()
    pinned = ""
    UserDefaults.standard.removeObject(forKey: "pinnedDevice")
    UserDefaults.standard.removeObject(forKey: "playlistPins")
    UserDefaults.standard.removeObject(forKey: "calibration")
    sequence = PlaybackSequence()
    feedback = nil
    loginError = nil
    grant = nil
    #if os(iOS)
      car = CarProfile()
      car.clear()
    #endif
    checking = true
    recent = []
    UserDefaults.standard.removeObject(forKey: "spotifyLyrics")
    lyricsEnabled = true
    Task { await LyricsLibrary.shared.clear() }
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
      queuedSkip = nil
      command?.cancel()
      sequence = PlaybackSequence()
      checking = true
      if connected { message = "Checks paused" }
      return
    }
    #if os(iOS)
      // A widget can first launch the app while protected data is locked.
      if grant == nil && UIApplication.shared.isProtectedDataAvailable { grant = Grant.load() }
    #endif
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
    let library =
      reply.scope.map(SessionLogin.hasAccess)
      ?? (fields["grant_type"] == "refresh_token" ? hasLibrary : false)
    if fields["grant_type"] == "authorization_code" && !library { throw SessionError.invalidScope }
    let renewing = fields["grant_type"] == "refresh_token"
    let next = Grant(
      client: client, refresh: refresh, controls: controls, library: library,
      driveWhileLocked: renewing ? grant?.driveWhileLocked : nil)
    if grant?.refresh != refresh || grant?.client != client || grant?.controls != controls
      || grant?.library != library || next.driveWhileLocked != grant?.driveWhileLocked
    {
      try next.save()
    }
    grant = next
    #if os(iOS)
      if !renewing {
        car = CarProfile()
        car.clear()
      }
    #endif
    access = reply.access_token
    expires = Date().addingTimeInterval(Double(reply.expires_in) - 60)
  }

  enum Problem: LocalizedError {
    case offline, permission, missing, limited, choose, expired
    var errorDescription: String? {
      switch self {
      case .offline: "Couldn’t reach Spotify. Try again."
      case .permission: "Spotify does not allow this action for this account or device."
      case .missing: "Spotify couldn’t find this item or player. Open Spotify and try again."
      case .limited: "Spotify requested a pause. Please try again later."
      case .choose: "Choose a speaker for this record."
      case .expired: "Reconnect Spotify to grant access to playback and your library."
      }
    }
  }

  private func authorize() async throws -> String {
    guard let grant else { throw Problem.expired }
    if expires > Date(), let access { return access }
    if refreshTask == nil {
      refreshID = UUID()
      let generation = refreshID
      refreshTask = Task {
        defer { if generation == refreshID { refreshTask = nil } }
        try await token(
          client: grant.client,
          fields: ["grant_type": "refresh_token", "refresh_token": grant.refresh])
      }
    }
    try await refreshTask?.value
    try Task.checkCancellation()
    guard let access else { throw SessionError.denied }
    return access
  }

  private func api(_ request: URLRequest) async throws -> (Data, Int, Micros, Micros) {
    let epoch = loginID
    guard request.url?.host == "api.spotify.com", request.url?.scheme == "https" else {
      throw Problem.permission
    }
    guard retryAt <= Date() else { throw Problem.limited }
    for attempt in 0...1 {
      let bearer = try await authorize()
      try Task.checkCancellation()
      guard connected, epoch == loginID else { throw CancellationError() }
      var outbound = request
      outbound.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
      let sent = uptime()
      let (data, response) = try await network.data(for: outbound)
      let received = uptime()
      try Task.checkCancellation()
      guard let http = response as? HTTPURLResponse, epoch == loginID, connected else {
        throw Problem.offline
      }
      switch http.statusCode {
      case 200...299: return (data, http.statusCode, sent, received)
      case 401:
        if access == bearer { access = nil }
        if attempt == 1 { throw SessionError.denied }
      case 403: throw Problem.permission
      case 404: throw Problem.missing
      case 429:
        retryAt = Date().addingTimeInterval(
          max(1, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60))
        throw Problem.limited
      default: throw Problem.offline
      }
    }
    throw Problem.offline
  }

  func library(_ shelf: Shelf, parent: Release?, offset: Int) async throws -> LibraryPage {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if previewArguments.contains("--preview-library") {
        let titles =
          parent != nil || shelf == .songs
          ? [
            "After Rain", "The Lantern", "North Shore", "Into Light", "Port of Call", "Rain Check",
            "Sea Salt", "Sun in the West", "Adrift", "The Waterline", "Soft Weather", "Still",
          ]
          : shelf == .albums
            ? [
              "After Rain", "Table for Two", "Cerulean", "Silk", "Sunroom", "Muse", "Marseille",
              "The Long Goodbye", "Melt", "Overlap", "Out Loud", "Sundown",
            ]
            : [
              "Night drive", "Tide pools", "Acoustic hour", "Crescent", "Wide awake", "Unwind",
              "Laurel Canyon", "Heat haze", "Colour study", "Slow Sundays", "Dancing on my own",
              "Daylight",
            ]
        let credits = [
          "Still Water", "Juniper", "Dear Frances", "Akira Sora", "Leila Grey", "Théo", "Louise",
          "Gold Hour", "Rin", "Fisher", "Nana", "Elliott",
        ]
        let paged = previewArguments.contains("--paged")
        if paged { try await Task.sleep(for: .milliseconds(145)) }
        let entries = titles.enumerated().map { i, title in
          let artist = parent?.shelf == .albums ? (parent?.detail ?? credits[i]) : credits[i]
          return [
            "name": offset == 0
              ? title
              : (offset == 36 && i == 0 ? "Daybreak Finale" : title + " " + String(offset + i)),
            "id": shelf.rawValue + String(offset + i), "artists": [["name": artist]],
            "duration_ms": 168000 + i * 8100,
          ] as [String: Any]
        }
        let items = parent?.id == "Albums1" ? Array(entries.prefix(1)) : entries
        var response: [String: Any] = ["items": items, "offset": offset]
        if paged && offset < 36 { response["next"] = "local" }
        return try LibraryPage(
          data: JSONSerialization.data(withJSONObject: response),
          shelf: shelf, parent: parent)
      }
    #endif
    guard hasLibrary else { throw Problem.expired }
    let reply = try await api(LibraryPage.request(shelf, parent: parent, offset: offset))
    return try LibraryPage(data: reply.0, shelf: shelf, parent: parent)
  }
  var destination: Endpoint? { Endpoint.select(devices, platform: .here, pinned: pinned) }
  func choose(_ id: String) {
    pinned = id
    UserDefaults.standard.set(id, forKey: "pinnedDevice")
  }
  func discover() async throws {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if proof {
        let sample = """
          [{"id":"remote","name":"Kitchen speaker","type":"Speaker","is_restricted":false,"is_private_session":false},
           {"id":"outdoor","name":"Terrace","type":"Speaker","is_restricted":false,"is_private_session":false}]
          """
        devices = try JSONDecoder().decode([Endpoint].self, from: Data(sample.utf8))
        return
      }
    #endif
    let id = UUID()
    discoveryID = id
    struct Players: Decodable { let devices: [Endpoint] }
    let reply = try await api(
      URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/devices")!))
    try Task.checkCancellation()
    guard id == discoveryID else { throw CancellationError() }
    devices = try JSONDecoder().decode(Players.self, from: reply.0).devices.filter(\.controllable)
  }

  func play(_ entry: Release, parent: Release? = nil, device: String? = nil) {
    let choice = Selection(entry: entry, parent: parent)
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if previewArguments.contains("--preview-library") {
        if track == nil && device == nil && destination == nil {
          showOutputs(for: choice)
          return
        }
        let name =
          devices.first(where: { $0.id == (device ?? destination?.id) })?.name ?? track?.device
          ?? "Kitchen speaker"
        sending = true
        command = Task {
          defer { sending = false }
          try? await Task.sleep(for: .milliseconds(850))
          guard !Task.isCancelled else { return }
          let demo: [String: Any] = [
            "device": [
              "is_active": true, "is_private_session": false, "type": "Speaker",
              "name": name, "id": device ?? destination?.id ?? "remote",
            ] as [String: Any],
            "item": [
              "name": entry.name, "id": entry.id, "type": "track",
              "artists": [["name": entry.detail]],
              "album": ["name": parent?.name ?? entry.name], "duration_ms": 180000,
            ] as [String: Any],
            "currently_playing_type": "track", "progress_ms": 0, "is_playing": true,
          ]
          if let body = try? JSONSerialization.data(withJSONObject: demo) {
            let t = uptime()
            sequence.begin(at: t, requestedID: entry.id, fromShelf: true, sleeve: entry.name)
            follow(body, code: 200, start: t, end: t)
            started += 1
          }
        }
        return
      }
    #endif
    perform(selection: choice) {
      if let device {
        guard self.devices.contains(where: { $0.controllable && $0.id == device }) else {
          throw Problem.choose
        }
        return try entry.play(device: device, parent: parent)
      }
      if let current = self.track, current.position(at: uptime()) != nil {
        guard current.canStartItem, let id = current.deviceID else { throw Problem.choose }
        return try entry.play(device: id, parent: parent)
      }
      // Do not redirect a playing session to a saved idle preference.
      let (data, code, start, end) = try await self.playbackState()
      switch SessionStatus.response(code: code, body: data) {
      case .idle:
        try await self.discover()
        guard let id = self.destination?.id else { throw Problem.choose }
        return try entry.play(device: id, parent: parent)
      case .playing, .paused:
        self.follow(data, code: code, start: start, end: end)
        guard let current = self.track, current.canStartItem, let id = current.deviceID else {
          throw Problem.choose
        }
        return try entry.play(device: id, parent: parent)
      case .privateSession: throw Problem.permission
      default: throw Problem.offline
      }
    }
  }
  func send(_ action: PlaybackCommand, song: Recording) {
    if sequence.waiting, let before = sequence.snapshot, before.song == song,
      action == .next || action == .previous, before.allows(action), before.deviceID != nil
    {
      queuedSkip = action
      queuedOutput = before.deviceID
      queueExpires = uptime() + 4_500_000
      return
    }
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if proof {
        if action == .next || action == .previous { demoSkip(backwards: action == .previous) }
        return
      }
    #endif
    guard let track, track.song == song, track.position(at: uptime()) != nil else {
      feedback = "Waiting for Spotify to refresh."
      return
    }
    guard let request = action.request(for: track), track.deviceID != nil else {
      feedback = Problem.permission.localizedDescription
      return
    }
    perform(action: action) { request }
  }
  private func perform(
    selection: Selection? = nil, action: PlaybackCommand? = nil,
    _ build: @escaping @MainActor () async throws -> URLRequest
  ) {
    guard active, !busy, !sending, connected else { return }
    if changing {
      feedback = "Waiting for Spotify to confirm the player."
      return
    }
    guard canControl else {
      feedback = Problem.expired.localizedDescription
      return
    }
    sending = true
    poll?.cancel()
    let skip = action == .previous || action == .next
    if skip { sequence.begin(at: uptime(), backwards: action == .previous) }

    command = Task {
      defer {
        sending = false
        if active && connected && !busy { observe() }
      }
      do {
        let request = try await build()
        try Task.checkCancellation()
        _ = try await api(request)
        try Task.checkCancellation()
        if let selection {
          let entry = selection.entry
          sequence.begin(
            at: uptime(), requestedID: entry.shelf == .songs ? entry.id : nil, fromShelf: true,
            sleeve: entry.name)
          started += 1
        }
        try await Task.sleep(for: .milliseconds(skip || selection != nil ? 150 : 350))
      } catch {
        if !Task.isCancelled {
          if skip {
            queuedSkip = nil
            sequence.cancel()
          }
          if let selection, let problem = error as? Problem,
            problem == .choose || problem == .missing
          {
            showOutputs(for: selection)
            return
          }
          feedback =
            (error as? Problem)?.localizedDescription
            ?? "Couldn’t confirm the change. Check Spotify."
        }
      }
    }
  }
  private func playbackState() async throws -> (Data, Int, Micros, Micros) {
    try await api(URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!))
  }

  // The playback endpoint is account-wide. A saved idle output only matters when
  // starting music; neither device discovery nor control rights gate lyrics.
  @discardableResult
  private func follow(_ body: Data, code: Int, start: Micros, end: Micros) -> Int {
    // Spotify Connect can briefly have no active device while switching rooms.
    // Confirm one empty poll quickly, but never delay a private or unsupported state.
    checking = false
    let status = SessionStatus.response(code: code, body: body)
    if status == .idle || (status != .privateSession && end - start > 3_000_000),
      sequence.transient(at: end)
    {
      return 1
    }
    if code == 200,
      let current = PlayingTrack(
        body: body, sent: start, received: end, previous: sequence.snapshot)
    {
      guard sequence.accept(current, sent: start, now: end) else {
        // Do not leave a stalled clock or failed command on screen indefinitely.
        if sequence.snapshot?.position(at: end) == nil && !sequence.waiting {
          if !sequence.transient(at: end) { message = "Checking Spotify…" }
        } else if let change = sequence.change, sequence.waiting, end - change.began > 6_000_000 {
          sequence = PlaybackSequence()
          message = "Checking Spotify…"
        }
        return 1
      }
      if current.playing, !current.song.id.isEmpty, current.song.id != recent.first?.id {
        recent.removeAll { $0.id == current.song.id }
        recent.insert(Release(current), at: 0)
        if recent.count > 12 { recent.removeLast() }
      }
      message = current.outputLabel
      resumeQueue()
      return 2
    }
    queuedSkip = nil
    sequence = PlaybackSequence()
    message =
      status == .privateSession ? "Private session" : "Pick a record to play"
    return code == 204 ? 3 : 5
  }

  private func observe() {
    poll?.cancel()
    #if os(macOS)
      if readingDesktop { observeDesktop(); return }
    #endif
    poll = Task {
      var backoff = 3
      if sequence.snapshot == nil && !busy { message = "Checking Spotify…" }
      while !Task.isCancelled && active && connected {
        var delay = 3
        do {
          if retryAt > Date() { throw Problem.limited }
          let (body, code, start, end) = try await playbackState()
          try Task.checkCancellation()
          delay = follow(body, code: code, start: start, end: end)
          if Task.isCancelled { return }
          backoff = 3
        } catch {
          guard !Task.isCancelled else { return }
          checking = false
          let retrySoon = sequence.transient(at: uptime())
          switch error {
          case SessionError.denied:
            disconnect()
            message = "Please reconnect Spotify."
            return
          case SessionError.limited(let seconds):
            retryAt = Date().addingTimeInterval(Double(seconds))
            message = Problem.limited.localizedDescription
          default:
            message = (error as? Problem)?.localizedDescription ?? "Spotify unavailable. Retrying…"
          }
          delay = retrySoon ? 1 : backoff
          backoff = min(60, backoff * 2)
        }
        if sequence.waiting && retryAt <= Date() {
          try? await Task.sleep(for: .milliseconds(650))
        } else {
          try? await Task.sleep(for: .seconds(delay))
        }
      }
    }
  }
}

#if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
  extension SpotifySession {
    var proof: Bool { previewArguments.contains("--proof") }
    private func demoSkip(backwards: Bool) {
      guard !changing, let current = track else { return }
      sequence.begin(at: uptime(), backwards: backwards)
      command = Task {
        do {
          try await Task.sleep(for: .milliseconds(120))
          let stale = uptime()
          follow(Data(), code: 204, start: stale, end: stale)
          try await Task.sleep(for: .milliseconds(170))
          sequence.accept(current, sent: uptime(), now: uptime())
          try await Task.sleep(for: .milliseconds(180))
          let title =
            backwards ? "After Rain" : current.song.title == "Cerulean" ? "North Shore" : "Cerulean"
          let body = try JSONSerialization.data(withJSONObject: [
            "device": [
              "name": current.device, "id": current.deviceID ?? "remote", "is_active": true,
              "is_private_session": false, "type": "Speaker",
            ] as [String: Any],
            "item": [
              "name": title, "id": title, "type": "track",
              "artists": [["name": backwards ? "Still Water" : "Dear Frances"]],
              "duration_ms": 180000,
            ] as [String: Any],
            "progress_ms": 0, "is_playing": true,
          ])
          let now = uptime()
          follow(body, code: 200, start: now, end: now)
          try await Task.sleep(for: .milliseconds(160))
          sequence.accept(current, sent: uptime(), now: uptime())
        } catch {}
      }
    }
    func preview() {
      checking = false
      lyricsEnabled = true
      grant = Grant(client: "", refresh: "", controls: true, library: true)
      if proof {
        if previewArguments.contains("--metadata-proof") {
          message = "Pick a record to play"
          poll = Task {
            // The user starts a track in a different app while the viewer waits.
            try? await Task.sleep(for: .seconds(13))
            guard !Task.isCancelled else { return }
            let album = previewArguments.contains("--search-proof") ? "Cover Sessions" : "After Rain"
            let report = """
              {"device":{"is_active":true,"is_private_session":false,"type":"Speaker","name":"Kitchen speaker","id":"remote"},
               "item":{"id":"afterRain","name":"After Rain","type":"track","artists":[{"name":"Still Water"}],
               "album":{"name":"\(album)"},"duration_ms":120000},"currently_playing_type":"track",
               "progress_ms":21000,"is_playing":true}
              """
            for step in 0..<14 {
              guard !Task.isCancelled else { return }
              let progress = step < 5 ? 21000 + step * 2000 : 2000
              var body = report.replacingOccurrences(of: "21000", with: String(progress))
              if step >= 5 {
                body = body.replacingOccurrences(of: "After Rain", with: "Quiet Crossing")
                  .replacingOccurrences(of: "afterRain", with: "quietCrossing")
                  .replacingOccurrences(of: "\"is_playing\":true", with: "\"is_playing\":false")
              }
              let now = uptime()
              follow(Data(body.utf8), code: 200, start: now, end: now)
              try? await Task.sleep(for: .seconds(2))
            }
          }
          return
        }
        if previewArguments.contains("--double-skip") {
          poll = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled, let song = track?.song else { return }
            send(.next, song: song)
            try? await Task.sleep(for: .milliseconds(90))
            if !Task.isCancelled { send(.next, song: song) }
          }
        }
        if previewArguments.contains("--idle") {
          pinned = ""
          message = "Pick a record to play"
          return
        }
        if previewArguments.contains("--swap") {
          poll = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            demoSkip(backwards: false)
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            demoSkip(backwards: true)
          }
        }
        let fixture = """
          {"device":{"is_active":true,"is_private_session":false,"type":"Speaker","name":"Kitchen speaker","id":"remote"},
           "item":{"name":"After Rain","type":"track","artists":[{"name":"Still Water"}],
           "album":{"name":"After Rain"},"duration_ms":40000},"currently_playing_type":"track",
           "progress_ms":1000,"is_playing":true}
          """
        let now = uptime()
        follow(Data(fixture.utf8), code: 200, start: now, end: now)
        if previewArguments.contains("--handoff"), poll == nil {
          poll = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            let gap = uptime()
            follow(Data(), code: 204, start: gap, end: gap)
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let next = fixture.replacingOccurrences(of: "Kitchen speaker", with: "Terrace")
              .replacingOccurrences(of: "remote", with: "outdoor")
              .replacingOccurrences(of: "1000,", with: "7000,")
            let sample = uptime()
            follow(Data(next.utf8), code: 200, start: sample, end: sample)
          }
        }
        return
      }
      let json = """
        {"device":{"is_active":true,"is_private_session":false,"type":"Smartphone","name":"iPhone"},
         "item":{"name":"Yellow","type":"track","artists":[{"name":"Coldplay"}],
         "album":{"name":"Parachutes"},"duration_ms":266773},"currently_playing_type":"track",
         "progress_ms":48000,"is_playing":true}
        """
      let time = uptime()
      follow(Data(json.utf8), code: 200, start: time, end: time)
    }
  }
#endif

#if os(iOS)
  extension SpotifySession {
    var driveWhileLocked: Bool { grant?.driveWhileLocked == true }
    func setDriveWhileLocked(_ enabled: Bool) throws {
      guard var updated = grant, UIApplication.shared.isProtectedDataAvailable else {
        throw Problem.expired
      }
      updated.driveWhileLocked = enabled
      #if DEBUG && targetEnvironment(simulator)
        if proof {
          grant = updated
          return
        }
      #endif
      try updated.save()
      grant = updated
      car.face.publish()
    }
    func setCarRecord(_ record: Release?) throws {
      var next = car
      next.record = record
      next.revision = UUID().uuidString
      guard next.face.publish() else { throw SessionError.storage }
      next.save()
      car = next
    }
    func setCarDevice(_ device: Endpoint?) {
      car.device = device?.id ?? ""
      car.name = device?.name
      car.save()
      car.face.publish()
    }
    func drive(_ request: DriveRequest) async -> DriveReply {
      guard !sending && !busy else { return .busy }
      if grant == nil { grant = Grant.load() }
      if !driveWhileLocked && !UIApplication.shared.isProtectedDataAvailable {
        DriveFace(note: DriveReply.locked.rawValue, until: .now.addingTimeInterval(12)).publish()
        return .locked
      }
      guard connected && canControl else {
        DriveFace(note: DriveReply.login.rawValue, until: .now.addingTimeInterval(15)).publish()
        return .login
      }
      let action: CarPlayback.Action
      switch request {
      case .start: action = .start(favorite: car.record)
      case .button(let operation, let revision):
        switch operation {
        case .toggle: action = .toggle
        case .previous: action = .previous
        case .next: action = .next
        case .preset:
          guard revision == car.revision, let item = car.record else { return car.report(.changed) }
          action = .preset(item)
        }
      }
      #if DEBUG && targetEnvironment(simulator)
        if proof {
          switch action {
          case .previous: demoSkip(backwards: true)
          case .next: demoSkip(backwards: false)
          default: break
          }
          return car.report(.preview)
        }
      #endif
      let epoch = loginID
      let configuration = car
      let locked = driveWhileLocked
      sending = true
      poll?.cancel()
      defer {
        sending = false
        if active && connected && !busy { observe() }
      }
      do {
        let (body, code, start, end) = try await playbackState()
        let current: PlayingTrack?
        switch SessionStatus.response(code: code, body: body) {
        case .playing, .paused:
          guard let track = PlayingTrack(body: body, sent: start, received: end) else {
            throw CarPlayback.Failure.unavailable
          }
          current = track
        case .idle:
          current = nil
          switch action {
          case .resume, .toggle, .preset: try await discover()
          case .previous, .next: break
          }
        case .privateSession: throw CarPlayback.Failure.restricted
        default: throw CarPlayback.Failure.unavailable
        }
        try Task.checkCancellation()
        guard loginID == epoch, car == configuration, locked == driveWhileLocked, !busy else {
          return .busy
        }
        guard driveWhileLocked || UIApplication.shared.isProtectedDataAvailable else {
          return .locked
        }
        let playback = try CarPlayback.request(
          action, current: current, devices: devices, selected: car.device)
        _ = try await api(playback)
        guard loginID == epoch, car == configuration else { return .changed }
        if active {
          switch action {
          case .previous: sequence.begin(at: uptime(), backwards: true)
          case .next: sequence.begin(at: uptime())
          case .preset(let item):
            sequence.begin(
              at: uptime(), requestedID: item.shelf == .songs ? item.id : nil, fromShelf: true)
            started += 1
          default: break
          }
        }
        switch action {
        case .toggle: return car.report(current?.playing == true ? .pausing : .resuming)
        case .resume: return car.report(.resuming)
        case .next: return car.report(.next)
        case .previous: return car.report(.previous)
        case .preset: return car.report(.starting)
        }
      } catch {
        guard loginID == epoch, car == configuration, !Task.isCancelled else { return .busy }
        switch error {
        case CarPlayback.Failure.alreadyPlaying: return car.report(.playing)
        case CarPlayback.Failure.otherOutput: return car.report(.other)
        case CarPlayback.Failure.multiplePlayers: return car.report(.ambiguous)
        case CarPlayback.Failure.nothingPlaying: return car.report(.empty)
        case CarPlayback.Failure.noPlayer, Problem.missing: return car.report(.missing)
        case CarPlayback.Failure.restricted, Problem.permission: return car.report(.unavailable)
        case SessionError.denied, Problem.expired: return car.report(.login)
        case Problem.limited, SessionError.limited: return car.report(.limited)
        default: return car.report(.failed)
        }
      }
    }
  }
#endif
