import CryptoKit
import Foundation

public struct Calibration: Codable, Sendable {
  private var offsets = [String: Int]()
  private var recent = [String]()
  public init(_ data: Data = Data()) {
    if !data.isEmpty, let old = try? JSONDecoder().decode(Self.self, from: data) { self = old }
  }
  public var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
  public static func key(song: Recording, output: String) -> String {
    let track =
      song.id.isEmpty
      ? [song.title, song.artist, song.album, String(song.duration)].joined(separator: "\u{1F}")
      : song.id
    return Data(SHA256.hash(data: Data((track + "\u{1e}" + output).utf8))).base64EncodedString()
  }
  public subscript(key: String) -> Int? {
    get { offsets[key] }
    set {
      recent.removeAll { $0 == key }
      if let value = newValue {
        offsets[key] = min(15000, max(-15000, value))
        recent.append(key)
        if recent.count > 500 { offsets.removeValue(forKey: recent.removeFirst()) }
      } else {
        offsets[key] = nil
      }
    }
  }
}
