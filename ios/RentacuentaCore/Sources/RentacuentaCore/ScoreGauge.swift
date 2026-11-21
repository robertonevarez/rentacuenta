import Foundation

/// A tier threshold drawn on the Puntaje gauge: a tick across the arc and its word outside it.
public struct ScoreGaugeTick: Sendable, Equatable, Identifiable {
  public let score: Double
  public let label: String
  public var id: Double { score }

  /// Where the tick sits along the arc, 0...1 from the left foot to the right foot.
  public var fraction: Double { ScoreGaugeGeometry.fraction(score) }
  /// The tick's angle in radians, counterclockwise from the right foot (see `ScoreGaugeGeometry.angle`).
  public var angle: Double { ScoreGaugeGeometry.angle(forFraction: fraction) }
}

/// The geometry of the half-circle gauge at the center of Puntaje: a 180° arc over the bowl, filled
/// from the left foot by score / 100 across the whole 0–100 range (not tier-relative), with ticks at
/// the tier thresholds so the tier never depends on color. Angles follow the math convention: π at
/// the left foot (score 0), π/2 at the top (50), 0 at the right foot (100). Points are relative to
/// the circle's center in screen coordinates (y grows downward).
public enum ScoreGaugeGeometry {
  public static let ticks: [ScoreGaugeTick] = [
    ScoreGaugeTick(score: ScoreTier.goodMin, label: "Bueno"),
    ScoreGaugeTick(score: ScoreTier.excellentMin, label: "Excelente"),
  ]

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

  /// Which point of a label's box (0...1 on each axis, like SwiftUI's `UnitPoint`) sits on the
  /// radius at that fraction, so the label always lies outside the arc: at the top the box sits
  /// above the point (bottom center anchor), at the right foot to its right (leading center anchor),
  /// in between up and to the right.
  public static func labelAnchor(forFraction fraction: Double) -> (x: Double, y: Double) {
    let angle = angle(forFraction: fraction)
    return (0.5 - 0.5 * cos(angle), 0.5 + 0.5 * sin(angle))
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
