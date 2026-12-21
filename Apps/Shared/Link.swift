import AksaraKit
import CryptoKit
import Foundation
import Network
import Security

enum Role: String, Codable, CaseIterable, Sendable {
  case tv = "Apple TV"
  case phone = "iPhone"
}

struct Packet: Codable, Sendable {
  enum Kind: String, Codable { case hello, confirm, ping, pong, snapshot, clear, command }
  enum Command: String, Codable { case toggle, previous, next }
  var version = 1
  let kind: Kind
  var role: Role?
  var t1: Micros?
  var t2: Micros?
  var t3: Micros?
  var anchor: AksaraKit.Anchor?
  var format: String?
  var text: String?
  var command: Command?
  var allowControls: Bool?
}

enum Secret {
  static func create() -> String {
    SymmetricKey(size: .bits128).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
  }
  static func valid(_ key: String) -> Bool {
    key.utf8.count == 32 && key.allSatisfy { "0123456789abcdef".contains($0) }
  }
  static func name(_ key: String) -> String {
    "Aksara-"
      + SHA256.hash(data: Data(key.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
  }
  private static func query(_ role: Role) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: role.rawValue,
      kSecAttrService as String: "local.aksara.pair.v1",
    ]
  }
  static func read(_ role: Role) -> String? {
    var request = query(role)
    request[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data, let key = String(data: data, encoding: .utf8), valid(key)
    else { return nil }
    return key
  }
  @discardableResult static func save(_ key: String?, _ role: Role) -> Bool {
    var request = query(role)
    let deleted = SecItemDelete(request as CFDictionary)
    guard let key else { return deleted == errSecSuccess || deleted == errSecItemNotFound }
    request[kSecValueData as String] = Data(key.utf8)
    request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(request as CFDictionary, nil) == errSecSuccess
  }
}

@MainActor final class Wire {
  // A unique random 128-bit credential per role. Only the opaque locator is advertised.
  static func parameters(_ key: String) -> NWParameters {
    precondition(Secret.valid(key))
    let tls = NWProtocolTLS.Options()
    let opts = tls.securityProtocolOptions
    let bytes = Data(key.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
    let identity = Data("Aksara-v1".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
    sec_protocol_options_add_pre_shared_key(
      opts, bytes as __DispatchData, identity as __DispatchData)
    sec_protocol_options_set_min_tls_protocol_version(opts, .TLSv12)
    sec_protocol_options_set_max_tls_protocol_version(opts, .TLSv12)
    sec_protocol_options_append_tls_ciphersuite(
      opts, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    let parameters = NWParameters(tls: tls, tcp: tcp)
    parameters.prohibitedInterfaceTypes = [.cellular]
    return parameters
  }
  private let connection: NWConnection
  private var stopped = false
  private var pending = 0
  var ready: (() -> Void)?
  var received: ((Packet) -> Void)?
  var ended: (() -> Void)?
  init(_ connection: NWConnection) { self.connection = connection }
  func start() {
    connection.stateUpdateHandler = { [weak self] state in
      MainActor.assumeIsolated {
        guard let self, !self.stopped else { return }
        switch state {
        case .ready:
          guard
            let tls = self.connection.metadata(definition: NWProtocolTLS.definition)
              as? NWProtocolTLS.Metadata,
            sec_protocol_metadata_get_negotiated_tls_ciphersuite(tls.securityProtocolMetadata)
              .rawValue == TLS_PSK_WITH_AES_128_GCM_SHA256
          else {
            self.close()
            return
          }
          self.ready?()
          self.receive(4, header: true)
        case .failed, .cancelled, .waiting: self.close()
        default: break
        }
      }
    }
    connection.start(queue: .main)
  }
  func close() {
    guard !stopped else { return }
    stopped = true
    connection.cancel()
    ended?()
    received = nil
    ready = nil
    ended = nil
  }
  func send(_ packet: Packet) {
    guard !stopped, pending < 24, let data = try? JSONEncoder().encode(packet),
      data.count <= (packet.kind == .snapshot ? 1_048_576 : 65536)
    else {
      close()
      return
    }
    var length = UInt32(data.count).bigEndian
    var frame = Data(bytes: &length, count: 4)
    frame += data
    pending += 1
    connection.send(
      content: frame,
      completion: .contentProcessed { [weak self] error in
        MainActor.assumeIsolated {
          self?.pending -= 1
          if error != nil { self?.close() }
        }
      })
  }
  private func receive(_ length: Int, header: Bool) {
    connection.receive(minimumIncompleteLength: length, maximumLength: length) {
      [weak self] data, _, _, error in
      MainActor.assumeIsolated {
        guard let self, !self.stopped else { return }
        guard error == nil, let data, data.count == length else {
          self.close()
          return
        }
        if header {
          let count = data.reduce(0) { $0 * 256 + Int($1) }
          #if os(macOS)
            let maxSize = 65536
          #else
            let maxSize = 1_048_576
          #endif
          guard (1...maxSize).contains(count) else {
            self.close()
            return
          }
          self.receive(count, header: false)
        } else {
          guard let packet = try? JSONDecoder().decode(Packet.self, from: data),
            packet.version == 1,
            length <= 65536 || packet.kind == .snapshot
          else {
            self.close()
            return
          }
          self.received?(packet)
          if !self.stopped { self.receive(4, header: true) }
        }
      }
    }
  }
}
