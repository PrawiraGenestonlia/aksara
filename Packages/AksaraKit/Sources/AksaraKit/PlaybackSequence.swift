import Foundation

/// One timeline for the player, shelf, mini player and lyric renderer. Only
/// accepted samples reach the presentation layer. Times are monotonic µs.
public struct PlaybackSequence: Sendable {
  public struct Change: Sendable {
    public let began: Micros
    public let backwards: Bool
    public let outgoing: String?
    public let outgoingPosition: Micros
    public let sleeve: String?
    public private(set) var confirmed: Micros?
    fileprivate mutating func land(_ time: Micros) { confirmed = time }
  }

  public init() {}
  public private(set) var snapshot: PlayingTrack?
  public private(set) var change: Change?
  public var waiting: Bool { change != nil && change?.confirmed == nil }
  public var track: PlayingTrack? { waiting || interrupted ? nil : snapshot }
  private var requested: String?
  private var previous: Recording?
  private var suppressUntil: Micros = 0
  private var echo: Recording?
  private var lastAccepted: Micros = -1
  private var emptySince: Micros?

  /// For a playlist/album, the actual first song is determined by the player.
  public mutating func begin(
    at now: Micros, backwards: Bool = false, requestedID: String? = nil, fromShelf: Bool = false,
    sleeve: String? = nil
  ) {
    requested = requestedID
    change = Change(
      began: now, backwards: backwards, outgoing: fromShelf ? nil : snapshot?.song.title,
      outgoingPosition: snapshot?.position(at: now) ?? 0, sleeve: fromShelf ? sleeve : nil)
    echo = nil
    emptySince = nil
  }

  public mutating func cancel() {
    change = nil
    requested = nil
    emptySince = nil
    echo = nil
  }

  /// Drop the previous song even when the service answers a new request
  /// with an old cached body. A new explicit intent can legitimately go back.
  @discardableResult
  public mutating func accept(_ sample: PlayingTrack, sent: Micros, now: Micros) -> Bool {
    guard sent >= lastAccepted, now >= sent else { return false }
    let old = snapshot
    let different = old?.song != sample.song
    let sameOutput = old?.deviceID == sample.deviceID
    let older = sameOutput && (sample.changedAt ?? Int64.max) < (old?.changedAt ?? 0)
    if older { return false }
    if let change, waiting {
      guard sent >= change.began else { return false }
      let elapsed = now - change.began
      if elapsed < 5_000_000 {
        if let requested, !sample.song.id.isEmpty, requested != sample.song.id { return false }
        // Next, Next can be followed by a late response for A while we are
        // already waiting for C. An explicit Previous or record pick is allowed.
        if different && !change.backwards && requested == nil && change.outgoing != nil,
          previous == sample.song && now < suppressUntil && sameOutput,
          (sample.changedAt ?? 0) <= (old?.changedAt ?? 0)
        {
          if echo != sample.song {
            echo = sample.song
            return false
          }
        }
        if !different {
          // Previous often restarts the current song. Also allow replaying
          // the same record when selected deliberately.
          let before = old?.position(at: change.began) ?? 0
          let after = sample.position(at: now) ?? sample.song.duration
          let restarted =
            after <= elapsed + 1_000_000
            && (before > after + 350_000 || (sample.changedAt ?? 0) > (old?.changedAt ?? 0)
              || requested == sample.song.id && elapsed >= 1_200_000)
          if !restarted { return false }
        }
      }
    } else if let old {
      if different && previous == sample.song && now < suppressUntil && sameOutput
        && (sample.changedAt ?? 0) <= (old.changedAt ?? 0)
      {
        // A single rollback is not a track change. Two fresh reports can
        // confirm an intentional return from another remote.
        if echo != sample.song {
          echo = sample.song
          return false
        }
      }
    }
    echo = nil
    emptySince = nil
    requested = nil
    if different {
      previous = old?.song
      suppressUntil = now + 5_000_000
    }
    if waiting {
      change?.land(now)
    } else if different, let old {
      change = Change(
        began: now, backwards: false, outgoing: old.song.title,
        outgoingPosition: old.position(at: now) ?? 0, sleeve: nil, confirmed: now)
    } else if let time = change?.confirmed, now - time > 2_000_000 {
      change = nil
    }
    lastAccepted = now
    snapshot = sample
    return true
  }

  /// A short empty poll or missing network response must never navigate to
  /// the shelf. A private or unsupported session is cleared by the caller.
  public mutating func transient(at now: Micros) -> Bool {
    guard snapshot != nil || waiting else { return false }
    if emptySince == nil { emptySince = now }
    if waiting, let change, now - change.began < 5_000_000 { return true }
    if let emptySince, now - emptySince < 2_000_000 { return true }
    self = Self()
    return false
  }
  public var interrupted: Bool { emptySince != nil }
}

/// A single monotonic clock drives both pressings. Replacing the track view
/// cannot replay the first half of the exchange or advance the lyric clock.
public struct RecordMotion: Sendable {
  public let exit, arrival, lift, visibility: Double
  public let placement: Double
  public let direction: Double
  public let outgoingAngle: Double
  public init(_ change: PlaybackSequence.Change?, at now: Micros, still: Bool = false) {
    func ease(_ elapsed: Micros, _ length: Double) -> Double {
      let x = min(1, max(0, Double(elapsed) / length))
      return x * x * (3 - 2 * x)
    }
    outgoingAngle = still ? 0 : Double(change?.outgoingPosition ?? 0) * 39 / 1e6
    direction = change?.backwards == true ? -1 : 1
    // A disc already drawn out of its sleeve is visible on the first
    // confirmed frame. The animator carries it to the spindle without
    // running the empty-deck part of a skipping gesture.
    if let change, change.sleeve != nil, !still {
      let elapsed = change.confirmed.map { now - $0 } ?? 0
      placement = ease(elapsed - 92_000, 515_000)
      arrival = 1
      exit = 1
      lift = 1 - ease(elapsed - 546_000, 220_000)
      visibility = 1 - ease(elapsed - 660_000, 300_000)
      return
    }
    placement = 1
    guard let change, !still else {
      exit = 1
      arrival = 1
      lift = change != nil && change?.confirmed == nil ? 1 : 0
      visibility = lift
      return
    }
    let age = now - change.began
    exit = change.outgoing == nil ? 1 : ease(age - 65_000, 405_000)
    // Slide an unprinted record halfway in during a slow response.
    // Both halves use the same curve through the instant of confirmation.
    let approach = 0.58 * ease(age - 115_000, 540_000)
    guard let landed = change.confirmed else {
      lift = ease(age, 160_000)
      arrival = approach
      visibility = 1
      return
    }
    let time = now - max(landed, change.began + 150_000)
    arrival = approach + (1 - approach) * ease(time, 475_000)
    lift = ease(age, 160_000) * (1 - ease(time - 405_000, 215_000))
    visibility = 1 - ease(time - 460_000, 310_000)
  }
}
