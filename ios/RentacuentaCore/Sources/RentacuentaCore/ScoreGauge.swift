import Foundation

/// A score marked on the Puntaje gauge: a tier threshold (an unlabeled tick across the arc) or an
/// end of the scale (its number under that foot of the arc).
public struct ScoreGaugeMark: Sendable, Equatable, Identifiable {
  public let score: Double
  public var id: Double { score }

  /// The score as an end label shows it: "0", "100".
  public var label: String { String(Int(score.rounded())) }
  /// Where the mark sits along the arc, 0...1 from the left foot to the right foot.
  public var fraction: Double { ScoreGaugeGeometry.fraction(score) }
  /// The mark's angle in radians, counterclockwise from the right foot (see `ScoreGaugeGeometry.angle`).
  public var angle: Double { ScoreGaugeGeometry.angle(forFraction: fraction) }
}

/// The geometry of the half-circle gauge at the center of Puntaje: a 180° arc over the bowl, filled
/// from the left foot by score / 100 across the whole 0–100 range (not tier-relative), with
/// unlabeled ticks at the tier thresholds and "0" and "100" under the feet; the tier itself is the
/// word under the gauge, so it never depends on color. Angles follow the math convention: π at the
/// left foot (score 0), π/2 at the top (50), 0 at the right foot (100). Points are relative to the
/// circle's center in screen coordinates (y grows downward).
public enum ScoreGaugeGeometry {
  public static let ticks: [ScoreGaugeMark] = [
    ScoreGaugeMark(score: ScoreTier.goodMin),
    ScoreGaugeMark(score: ScoreTier.excellentMin),
  ]

  /// The ends of the scale, labeled under each foot.
  public static let ends: [ScoreGaugeMark] = [ScoreGaugeMark(score: 0), ScoreGaugeMark(score: 100)]

  /// score / 100, clamped to 0...1; no score (nil) draws an empty track.
  public static func fraction(_ score: Double?) -> Double {
    guard let score, score.isFinite else { return 0 }
    return min(1, max(0, score / 100))
  }

  /// Radians: π at fraction 0, 0 at fraction 1.
  public static func angle(forFraction fraction: Double) -> Double {
    Double.pi * (1 - min(1, max(0, fraction)))
  }

  public static func degrees(forFraction fraction: Double) -> Double {
    angle(forFraction: fraction) * 180 / Double.pi
  }

  /// The point at `radius` from the center along the arc, y downward.
  public static func point(forFraction fraction: Double, radius: Double) -> (x: Double, y: Double) {
    let angle = angle(forFraction: fraction)
    return (radius * cos(angle), -radius * sin(angle))
  }

  /// The horizontal center of a foot of the arc (fraction 0 or 1), where its end label is
  /// centered: the middle of the stroke, half a stroke inside the outer `radius`.
  public static func footCenterX(forFraction fraction: Double, radius: Double, stroke: Double) -> Double {
    point(forFraction: fraction, radius: max(0, radius - stroke / 2)).x
  }
}
/// How the gauge and the number move when a score is drawn: the first time a score shows this
/// session it fills from 0 and counts up; a later change animates from the last score shown, and a
/// rise (which includes moving up a tier) plays the success haptic. Reduce Motion draws the new value
/// at once with no haptic. Scores are compared in tenths, as they are shown.
public struct ScoreGaugeMotion: Equatable, Sendable {
  public enum Change: Equatable, Sendable {
    /// Nothing to animate: the same score, or no score.
    case none
    /// The first score shown this session: fill from 0.
    case reveal
    case rise
    case fall
  }

  public let change: Change
  public let animated: Bool
  public let haptic: Bool

  /// - Parameters:
  ///   - previous: the score last drawn this session, nil if none was yet.
  ///   - current: the score to draw now, nil for none (an empty track).
  public init(from previous: Double?, to current: Double?, reduceMotion: Bool) {
    let change: Change
    if let current {
      if let previous {
        let now = (current * 10).rounded(), before = (previous * 10).rounded()
        change = now > before ? .rise : now < before ? .fall : .none
      } else {
        change = .reveal
      }
    } else {
      change = .none
    }
    self.change = change
    animated = change != .none && !reduceMotion
    haptic = change == .rise && !reduceMotion
  }
}
