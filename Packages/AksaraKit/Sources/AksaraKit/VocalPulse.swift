import Foundation

/// A conservative timing estimate from lyric onsets. No audio or network input.
/// Prefer exact attacks, and use a pulse between them only if the onsets agree.
public struct VocalPulse: Sendable {
  public let period: Double?
  public let confidence: Double
  private let origin: Double

  init(_ cues: [Cue]) {
    let starts = cues.prefix(192).map { Double($0.start) / 1e6 }
    guard starts.count >= 8, let first = starts.first, let last = starts.last, last - first >= 10
    else {
      period = nil
      confidence = 0
      origin = 0
      return
    }
    let turn = 2 * Double.pi
    // Phase coherence rejects coincidences between a few adjacent phrases.
    // Refine the period near the strongest peak to avoid drift on long songs.
    var peak = 0.0
    var winner = 0.0
    var offset = 0.0
    func measure(_ step: Double) {
      var x = 0.0
      var y = 0.0
      for t in starts {
        let angle = turn * (t - first) / step
        x += cos(angle)
        y += sin(angle)
      }
      let support = hypot(x, y) / Double(starts.count)
      // Resolve equivalent subdivisions near a half-second pulse.
      if support > peak + 1e-8
        || (abs(support - peak) < 1e-8 && abs(step - 0.5) < abs(winner - 0.5))
      {
        peak = support
        winner = step
        offset = first + step * atan2(y, x) / turn
      }
    }
    for i in 360...860 { measure(Double(i) * 0.001) }
    let coarse = winner
    for i in -40...40 { measure(coarse + Double(i) * 0.000025) }
    let threshold = max(0.40, 2.68 / sqrt(Double(starts.count)))
    period = peak > threshold ? winner : nil
    confidence = period == nil ? 0 : min(1, (peak - threshold) / (1 - threshold) + 0.22)
    origin = offset
  }

  public func strength(at time: Micros, in cue: Cue) -> Double {
    guard time >= cue.start && time < cue.end else { return 0 }
    func crest(_ t: Double) -> Double {
      let x = (t - 0.06) / (t < 0.06 ? 0.058 : 0.135)
      return exp(-x * x)
    }
    let elapsed = Double(time - cue.start) / 1e6
    if !cue.spans.isEmpty {
      return cue.spans.reduce(0.0) {
        max($0, crest(Double(time - $1.start) / 1e6))
      }
    }
    guard let period else { return crest(elapsed) }
    let phase = Double(time) / 1e6 - origin
    let d = phase - ((phase - 0.06) / period).rounded() * period
    return max(crest(elapsed), confidence * crest(d))
  }
}
