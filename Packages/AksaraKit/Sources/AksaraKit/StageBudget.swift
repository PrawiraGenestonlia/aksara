/// Resolution of the environmental light pass, independent of lyric resolution.
/// React quickly to slow frames, but wait for sustained headroom before climbing.
public struct StageBudget: Sendable {
  private static let levels = [540, 675, 810, 900, 1080, 1260, 1440]
  private var scene = -1
  private var level = 4
  private var pressure = 0
  private var reserve = 0
  public init() {}
  public var height: Int { Self.levels[level] }

  public mutating func select(_ scene: Int) {
    guard self.scene != scene else { return }
    self.scene = scene
    // The observatory, pier and balloon valley trace more geometry per ray.
    level = [4, 39, 54].contains(scene) ? 2 : 4
    pressure = 0
    reserve = 0
  }
  public mutating func missed() {
    pressure += 3
    reserve = 0
    lowerIfNeeded()
  }
  public mutating func record(milliseconds ms: Double, scene: Int, height: Int) {
    guard scene == self.scene, height == self.height, ms.isFinite, ms > 0 else { return }
    if ms > 27 {
      pressure += ms > 36 ? 4 : 2
      reserve = 0
      lowerIfNeeded()
    } else {
      pressure = max(0, pressure - 1)
      reserve = ms < 16 ? reserve + 1 : max(0, reserve - 5)
      if reserve >= 100 && level + 1 < Self.levels.count {
        level += 1
        reserve = 0
      }
    }
  }
  private mutating func lowerIfNeeded() {
    if pressure >= 8 {
      level = max(0, level - 1)
      pressure = 0
    }
  }
}
