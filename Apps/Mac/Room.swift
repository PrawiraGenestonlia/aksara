import AksaraKit
import Network
import SwiftUI

@MainActor @Observable final class Output {
  let role: Role
  var status = "Off"
  var key: String?
  var awaiting = false
  var enabled = false
  var controls = false
  private var confirmed = false
  private var listener: NWListener?
  private var wire: Wire?
  private var sentEpoch: Micros?
  private var expiry: Task<Void, Never>?
  weak var player: Player?
  init(_ role: Role) { self.role = role }

  func start() {
    guard listener == nil else { return }
    let saved = Secret.read(role)
    let secret = saved ?? Secret.create()
    key = saved == nil ? secret : nil
    guard let service = try? NWListener(using: Wire.parameters(secret)) else {
      status = "Network unavailable"
      return
    }
    listener = service
    enabled = true
    service.service = .init(name: Secret.name(secret), type: "_aksara._tcp")
    service.newConnectionHandler = { [weak self, weak service] conn in
      MainActor.assumeIsolated {
        guard let self, let service, self.listener === service, self.wire == nil else {
          conn.cancel()
          return
        }
        self.accept(conn)
      }
    }
    service.stateUpdateHandler = { [weak self, weak service] state in
      MainActor.assumeIsolated {
        guard let self, let service, self.listener === service else { return }
        switch state {
        case .failed:
          self.stop()
          self.status = "Local network unavailable"
        case .ready: self.status = "Waiting for \(self.role.rawValue)"
        default: break
        }
      }
    }
    service.start(queue: .main)
  }
  private func accept(_ connection: NWConnection) {
    let link = Wire(connection)
    wire = link
    link.ended = { [weak self] in
      self?.wire = nil
      self?.awaiting = false
      self?.confirmed = false
      self?.sentEpoch = nil
      self?.status = "Disconnected"
    }
    link.received = { [weak self] packet in self?.handle(packet) }
    expiry = Task { [weak link] in
      try? await Task.sleep(for: .seconds(45))
      if !Task.isCancelled { link?.close() }
    }
    link.start()
  }
  private func handle(_ p: Packet) {
    if !confirmed {
      guard p.kind == .hello, p.role == role, !awaiting else {
        wire?.close()
        return
      }
      awaiting = true
      if key == nil { approve() } else { status = "Confirm the requesting \(role.rawValue)" }
      return
    }
    if p.kind == .ping, let t = p.t1 {
      wire?.send(Packet(kind: .pong, t1: t, t2: uptime(), t3: uptime()))
    } else if p.kind == .command, role == .phone, controls, let player, let command = p.command,
      let a = p.anchor, a.epoch == sentEpoch, a.epoch == player.epoch,
      a.valid, (0..<4_000_000).contains(uptime() - a.host)
    {
      switch command {
      case .toggle: player.toggle()
      case .previous: player.select(max(0, player.index - 1), play: true)
      case .next: player.select(player.index + 1, play: true)
      }
    }
  }
  func approve() {
    guard awaiting, wire != nil else { return }
    expiry?.cancel()
    let saved = key.map { Secret.save($0, role) } ?? true
    key = nil
    confirmed = true
    awaiting = false
    status = saved ? "Connected" : "Connected for this session"
    wire?.send(Packet(kind: .confirm))
    player?.sample(immediate: true)
  }
  func publish(_ a: AksaraKit.Anchor?, _ media: Track.Loaded?) {
    guard confirmed else { return }
    guard let a, let media else {
      sentEpoch = nil
      wire?.send(Packet(kind: .clear))
      return
    }
    let change = sentEpoch != a.epoch
    sentEpoch = a.epoch
    wire?.send(
      Packet(
        kind: .snapshot, anchor: a, format: change ? media.format : nil,
        text: change ? media.raw : nil, allowControls: controls && role == .phone))
  }
  private var resumeAfterWake = false
  func suspend() {
    resumeAfterWake = enabled && key == nil
    stop()
  }
  func resume() {
    if resumeAfterWake { start() }
    resumeAfterWake = false
  }
  func stop() {
    expiry?.cancel()
    listener?.cancel()
    listener = nil
    wire?.close()
    enabled = false
    confirmed = false
    key = nil
    controls = false
    status = "Off"
  }
  func forget() {
    stop()
    if !Secret.save(nil, role) { status = "Keychain removal failed" }
  }
}

struct RoomPanel: View {
  @Bindable var output: Output
  var body: some View {
    Section(output.role.rawValue) {
      Text(output.status)
      if let key = output.key {
        Text("Enter this private key on your device.")
        Text(key).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
      }
      if output.awaiting { Button("Trust \(output.role.rawValue)") { output.approve() } }
      if output.enabled && output.role == .phone {
        Toggle("Allow Mac playback controls", isOn: $output.controls)
      }
      HStack {
        Button(output.enabled ? "Stop sharing" : "Connect") {
          if output.enabled { output.stop() } else { output.start() }
        }
        Button("Forget device") { output.forget() }
      }
    }
  }
}
