import AksaraKit
import Foundation
import Network

func uptime() -> Micros { Micros(ProcessInfo.processInfo.systemUptime * 1_000_000) }

@main @MainActor struct Loopback {
  @MainActor final class State {
    var server: Wire?
    var client: Wire?
    var reply = false, finished = false
  }
  static func run(match: Bool) async throws -> Bool {
    let key = Secret.create()
    let config = Wire.parameters(key)
    config.requiredInterfaceType = .loopback
    let listener = try NWListener(using: config)
    let result = State()
    listener.newConnectionHandler = { connection in
      MainActor.assumeIsolated {
        let wire = Wire(connection)
        result.server = wire
        wire.received = { [weak wire] p in
          if p.kind == .ping { wire?.send(Packet(kind: .pong, t1: p.t1)) }
        }
        wire.start()
      }
    }
    listener.stateUpdateHandler = { state in
      MainActor.assumeIsolated {
        guard case .ready = state, let port = listener.port else { return }
        let wire = Wire(
          NWConnection(
            host: "127.0.0.1", port: port, using: Wire.parameters(match ? key : Secret.create())))
        result.client = wire
        wire.ended = { result.finished = true }
        wire.ready = { [weak wire] in wire?.send(Packet(kind: .ping, t1: 5_312_500)) }
        wire.received = { p in
          result.reply = p.kind == .pong && p.t1 == 5_312_500
          result.finished = true
        }
        wire.start()
      }
    }
    listener.start(queue: .main)
    for _ in 0..<100 {
      try await Task.sleep(for: .milliseconds(50))
      if result.finished { break }
    }
    let completed = result.finished
    listener.cancel()
    result.server?.close()
    result.client?.close()
    return completed && result.reply == match
  }
  static func follow() async throws {
    let key = Secret.create()
    let params = Wire.parameters(key)
    params.requiredInterfaceType = .loopback
    let listener = try NWListener(using: params)
    let receiver = Receiver()
    let state = State()
    @Sendable func snapshot(_ epoch: Micros, _ word: String) -> Packet {
      let anchor = Anchor(
        epoch: epoch, sequence: 1, host: uptime(), position: 3_000_000, duration: 20_000_000,
        playing: true, error: 100000)
      return Packet(kind: .snapshot, anchor: anchor, format: "lrc", text: "[00:02]" + word)
    }
    listener.newConnectionHandler = { connection in
      MainActor.assumeIsolated {
        let server = Wire(connection)
        state.server = server
        server.received = { [weak server] p in
          if p.kind == .hello {
            server?.send(Packet(kind: .confirm))
            server?.send(snapshot(1, "Start"))
          }
          if p.kind == .ping {
            server?.send(Packet(kind: .pong, t1: p.t1, t2: uptime(), t3: uptime()))
          }
        }
        server.start()
      }
    }
    listener.stateUpdateHandler = { state in
      MainActor.assumeIsolated {
        if case .ready = state, let port = listener.port { receiver.testConnect(port, key: key) }
      }
    }
    listener.start(queue: .main)
    for _ in 0..<100 {
      try await Task.sleep(for: .milliseconds(30))
      if receiver.instant(uptime(), delay: 0) != nil { break }
    }
    guard let instant = receiver.instant(uptime(), delay: 0),
      receiver.score?.indices(at: instant) == [0]
    else {
      print("Late join failed: " + receiver.status)
      exit(1)
    }
    state.server?.send(snapshot(2, "Current"))
    state.server?.send(snapshot(1, "Obsolete"))
    try await Task.sleep(for: .milliseconds(200))
    guard receiver.score?.cues.first?.text == "Current",
      receiver.instant(uptime() + 4_100_000, delay: 0) == nil
    else {
      print("Lease or freshness failed")
      exit(1)
    }
    state.server?.close()
    try await Task.sleep(for: .milliseconds(200))
    guard receiver.score == nil, receiver.offset == nil else {
      print("Stale on disconnect")
      exit(1)
    }
    receiver.disconnect()
    listener.cancel()
    print(
      "Receiver joined mid-phrase after clock exchange, rejected a late score, expired the lease and cleared on disconnect."
    )
  }
  static func main() async throws {
    guard try await run(match: true) else {
      print("Matching key failed")
      exit(1)
    }
    print("TLS authenticated. Framed ping/pong passed.")
    guard try await run(match: false) else {
      print("Wrong key test failed")
      exit(1)
    }
    print("Wrong key rejected.")
    try await follow()
  }
}
