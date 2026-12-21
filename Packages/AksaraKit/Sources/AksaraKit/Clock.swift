import Foundation

public struct Anchor: Codable, Sendable {
  public let epoch, sequence, host, position, duration, error: Micros
  public let playing: Bool
  public init(
    epoch: Micros, sequence: Micros, host: Micros, position: Micros, duration: Micros,
    playing: Bool, error: Micros
  ) {
    self.epoch = epoch
    self.sequence = sequence
    self.host = host
    self.position = position
    self.duration = duration
    self.playing = playing
    self.error = error
  }
  public var valid: Bool {
    epoch >= 0 && sequence >= 0 && (0...10_000_000_000_000_000).contains(host)
      && (1...86_400_000_000).contains(duration) && (0...duration).contains(position)
      && (0...650_000).contains(error)
  }
}

public struct Timeline: Sendable {
  public private(set) var last: Anchor?
  private var history = [Anchor]()
  public init() {}
  @discardableResult public mutating func push(_ a: Anchor) -> Bool {
    guard a.valid else { return false }
    if let last {
      guard a.epoch >= last.epoch, a.host >= last.host else { return false }
      if a.epoch == last.epoch {
        guard a.sequence > last.sequence, a.duration == last.duration else { return false }
      } else {
        history.removeAll(keepingCapacity: true)
      }
    }
    history.append(a)
    last = a
    if history.count > 256 { history.removeFirst() }
    return true
  }
  public func sample(host: Micros, residual: Micros = 0, advance: Micros = 0, lease: Micros? = nil)
    -> Micros?
  {
    guard (0...10_000_000_000_000_000).contains(host),
      (-10_000_000...10_000_000).contains(residual),
      (-86_400_000_000...86_400_000_000).contains(advance), let last
    else { return nil }
    if let lease, host - last.host >= lease { return nil }
    let instant = host - residual
    guard let a = history.last(where: { $0.host <= instant }) else { return nil }
    return min(a.duration, a.position + (a.playing ? instant - a.host : 0)) + advance
  }
}

public struct Exchange: Sendable {
  public let offset, delay: Micros
  public init?(_ t1: Micros, _ t2: Micros, _ t3: Micros, _ t4: Micros) {
    guard [t1, t2, t3, t4].allSatisfy({ (0...10_000_000_000_000_000).contains($0) }),
      t4 >= t1, t3 >= t2, t4 - t1 >= t3 - t2
    else { return nil }
    offset = ((t2 - t1) + (t3 - t4)) / 2
    delay = (t4 - t1) - (t3 - t2)
  }
  public static func estimate(_ samples: [Self]) -> (offset: Micros, error: Micros)? {
    guard samples.count >= 8 else { return nil }
    let best = samples.sorted { $0.delay < $1.delay }.prefix(3).sorted { $0.offset < $1.offset }
    let spread = best[2].offset - best[0].offset
    return (best[1].offset, spread + (best.map(\.delay).max() ?? 0) / 2)
  }
}

public enum Tier: String, Sendable {
  case ambient, line, accent
  public static func select(
    trusted: Bool, age: Micros, error: Micros, validated: Bool, density: Double
  ) -> Self {
    guard trusted, (0..<4_000_000).contains(age), (0...650_000).contains(error) else {
      return .ambient
    }
    return validated && (0...4.8).contains(density) && age < 2_000_000 && error <= 150_000
      ? .accent : .line
  }
}
