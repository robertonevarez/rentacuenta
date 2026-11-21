import Foundation

/// How the score number moves when it is drawn: the first time a score shows this session it counts
/// up from 0; a later change animates from the last score shown, and a rise (which includes moving
/// up a tier) plays the success haptic. Reduce Motion draws the new value at once with no haptic.
/// Scores are compared in tenths, as they are shown.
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
  ///   - current: the score to draw now, nil for no score.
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
