import AksaraKit
import Network
import SwiftUI

@Observable @MainActor final class Receiver {
  #if os(tvOS)
    let role = Role.tv
  #else
    let role = Role.phone
  #endif
  var key = ""
  var status = "Waiting for a Mac"
  var connected = false
  var preview: Micros?
  var score: Score?
  var timeline = Timeline()
  var offset: Micros?
  private var mappingError: Micros = 0
  private var samples = [Exchange]()
  private var pending: Micros?
  private var browser: NWBrowser?
  private var wire: Wire?
  private var task: Task<Void, Never>?
  private var secret: String?
  private var lastSync: Micros = 0
  private var lastResponse: Micros = 0
  var controlsAllowed = false
  var room: String? { secret.map(Secret.name) }
  private(set) var pausedAt: Micros?

  func restore() {
    if let saved = Secret.read(role), preview == nil { connect(saved) }
  }
  func connect(_ value: String) {
    let value = value.lowercased().filter { !$0.isWhitespace }
    guard Secret.valid(value) else {
      status = "Enter the 32 characters shown on the Mac"
      return
    }
    disconnect()
    key = ""
    secret = value
    status = "Looking for your Mac…"
    let search = NWBrowser(for: .bonjour(type: "_aksara._tcp", domain: "local."), using: .tcp)
    browser = search
    search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
      MainActor.assumeIsolated {
        guard let self, let search, self.browser === search, self.wire == nil else { return }
        for result in results {
          if case .service(let name, _, _, _) = result.endpoint, name == Secret.name(value) {
            self.begin(result.endpoint, secret: value)
            return
          }
        }
      }
    }
    search.stateUpdateHandler = { [weak self, weak search] state in
      MainActor.assumeIsolated {
        guard let self, let search, self.browser === search else { return }
        switch state {
        case .failed, .waiting: self.status = "Check local network access"
        default: break
        }
      }
    }
    search.start(queue: .main)
  }
  #if AKSARA_LOOPBACK
    func testConnect(_ port: NWEndpoint.Port, key: String) {
      secret = key
      begin(.hostPort(host: "127.0.0.1", port: port), secret: key)
    }
  #endif
  private func begin(_ endpoint: NWEndpoint, secret: String) {
    browser?.cancel()
    browser = nil
    let link = Wire(NWConnection(to: endpoint, using: Wire.parameters(secret)))
    wire = link
    link.ready = { [weak self, weak link] in
      guard let self else { return }
      self.status = "Confirm on the Mac"
      link?.send(Packet(kind: .hello, role: self.role))
    }
    link.received = { [weak self] p in self?.receive(p) }
    link.ended = { [weak self] in
      guard let self else { return }
      self.disconnect()
      self.status = "Disconnected · retrying"
      self.task = Task {
        try? await Task.sleep(for: .seconds(2))
        #if !AKSARA_LOOPBACK
          if !Task.isCancelled { self.restore() }
        #endif
      }
    }
    link.start()
    task = Task {
      try? await Task.sleep(for: .seconds(50))
      if !Task.isCancelled && !connected { wire?.close() }
    }
  }
  private func ping() {
    pending = uptime()
    wire?.send(Packet(kind: .ping, t1: pending))
  }
  private func receive(_ p: Packet) {
    let now = uptime()
    guard connected else {
      guard p.kind == .confirm, let secret else {
        wire?.close()
        return
      }
      #if !AKSARA_LOOPBACK
        if Secret.read(role) != secret { Secret.save(secret, role) }
      #endif
      connected = true
      status = "Synchronising…"
      lastResponse = now
      samples = []
      ping()
      task?.cancel()
      task = Task {
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(1))
          guard !Task.isCancelled else { return }
          if uptime() - lastResponse >= 5_000_000 {
            wire?.close()
            return
          }
          if let a = timeline.last, let offset, uptime() + offset - a.host >= 4_000_000 {
            wire?.close()
            return
          }
          if uptime() - lastSync >= 15_000_000 && pending == nil {
            samples = []
            ping()
          }
        }
      }
      return
    }
    switch p.kind {
    case .pong:
      guard let t1 = p.t1, t1 == pending, let t2 = p.t2, let t3 = p.t3,
        let sample = Exchange(t1, t2, t3, now)
      else {
        wire?.close()
        return
      }
      samples.append(sample)
      if let mapping = Exchange.estimate(samples) {
        offset = mapping.offset
        mappingError = mapping.error
        pending = nil
        lastSync = now
        if timeline.last == nil { status = "Connected · waiting for playback" }
      } else {
        ping()
      }
    case .snapshot:
      guard let a = p.anchor, a.valid else {
        wire?.close()
        return
      }
      let changed = timeline.last?.epoch != a.epoch
      guard timeline.push(a) else { return }
      if changed {
        score = nil
        guard let text = p.text, let format = p.format else {
          wire?.close()
          return
        }
        score = try? Importer.read(text, format: format, duration: a.duration)
      }
      controlsAllowed = p.allowControls == true
      if a.playing { pausedAt = nil } else if pausedAt == nil { pausedAt = now }
      lastResponse = now
      status = a.playing ? (score == nil ? "Playing · ambient" : "Playing · line timing") : "Paused"
    case .clear:
      lastResponse = now
      score = nil
      timeline = Timeline()
      pausedAt = nil
      status = "Connected · waiting for playback"
    default: wire?.close()
    }
  }
  func instant(_ now: Micros, delay: Double) -> Micros? {
    if let preview, let score { return (now - preview) % score.duration }
    guard let offset, let a = timeline.last, now - lastSync < 20_000_000,
      mappingError + a.error <= 650_000,
      now + offset - a.host >= -mappingError,
      pausedAt.map({ now - $0 < 180_000_000 }) ?? true
    else { return nil }
    return timeline.sample(host: now + offset, residual: Micros(delay * 1000), lease: 4_000_000)
  }
  func command(_ action: Packet.Command) {
    guard connected, controlsAllowed, let a = timeline.last else { return }
    wire?.send(Packet(kind: .command, anchor: a, command: action))
  }
  func disconnect() {
    task?.cancel()
    task = nil
    wire?.ended = nil
    wire?.close()
    wire = nil
    browser?.cancel()
    browser = nil
    connected = false
    secret = nil
    preview = nil
    timeline = Timeline()
    score = nil
    offset = nil
    pending = nil
    pausedAt = nil
    controlsAllowed = false
    status = "Waiting for a Mac"
  }
  func forget() {
    disconnect()
    if !Secret.save(nil, role) { status = "Unable to remove key" }
  }
  func study(_ index: Int = 0) {
    disconnect()
    let names = ["01 - After Rain", "02 - Paper Birds", "03 - Senja"]
    guard
      let url = Bundle.main.url(
        forResource: names[index], withExtension: "lrc", subdirectory: "Samples"),
      let raw = try? String(contentsOf: url, encoding: .utf8)
    else { return }
    score = try? Importer.read(raw, duration: [40_000_000, 24_000_000, 26_000_000][index])
    preview = uptime()
    status = "Silent study"
  }
}
