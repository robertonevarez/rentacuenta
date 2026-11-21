import Foundation
import Testing

@testable import RentacuentaCore

@Suite struct ScoreGaugeGeometryTests {
  @Test func fractionOverTheWholeRange() {
    let cases: [(Double?, Double)] = [(0, 0), (59.9, 0.599), (60, 0.6), (79.8, 0.798), (80, 0.8), (100, 1), (nil, 0)]
    for (score, fraction) in cases {
      #expect(abs(ScoreGaugeGeometry.fraction(score) - fraction) < 0.000_001, "score \(String(describing: score))")
    }
    #expect(ScoreGaugeGeometry.fraction(120) == 1)
    #expect(ScoreGaugeGeometry.fraction(-5) == 0)
    #expect(ScoreGaugeGeometry.fraction(.nan) == 0)
  }

  @Test func ticksAtTheTierThresholds() {
    #expect(ScoreGaugeGeometry.ticks.map(\.score) == [60, 80])
    let degrees = ScoreGaugeGeometry.ticks.map { $0.angle * 180 / Double.pi }
    #expect(abs(degrees[0] - 72) < 0.000_001)
    #expect(abs(degrees[1] - 36) < 0.000_001)
  }

  @Test func anglesFromFootToFoot() {
    #expect(abs(ScoreGaugeGeometry.degrees(forFraction: 0) - 180) < 0.000_001)
    #expect(abs(ScoreGaugeGeometry.degrees(forFraction: 0.5) - 90) < 0.000_001)
    #expect(abs(ScoreGaugeGeometry.degrees(forFraction: 1)) < 0.000_001)
    #expect(abs(ScoreGaugeGeometry.degrees(forFraction: 2)) < 0.000_001)
  }

  @Test func pointsAreAboveTheCenter() {
    let left = ScoreGaugeGeometry.point(forFraction: 0, radius: 100)
    #expect(abs(left.x + 100) < 0.000_001 && abs(left.y) < 0.000_001)
    let top = ScoreGaugeGeometry.point(forFraction: 0.5, radius: 100)
    #expect(abs(top.x) < 0.000_001 && abs(top.y + 100) < 0.000_001)
    let bueno = ScoreGaugeGeometry.point(forFraction: 0.6, radius: 100)
    #expect(bueno.x > 0 && bueno.y < 0)
  }

  @Test func endsAreZeroAndOneHundredAtTheFeet() {
    #expect(ScoreGaugeGeometry.ends.map(\.score) == [0, 100])
    #expect(ScoreGaugeGeometry.ends.map(\.label) == ["0", "100"])
    #expect(ScoreGaugeGeometry.ends.map(\.fraction) == [0, 1])
    // The ends are not tier thresholds, so the arc carries no tick at its feet.
    #expect(Set(ScoreGaugeGeometry.ends.map(\.score)).isDisjoint(with: ScoreGaugeGeometry.ticks.map(\.score)))
  }

  @Test func endLabelsCenterUnderTheMiddleOfEachFoot() {
    #expect(abs(ScoreGaugeGeometry.footCenterX(forFraction: 0, radius: 160, stroke: 8) + 156) < 0.000_001)
    #expect(abs(ScoreGaugeGeometry.footCenterX(forFraction: 1, radius: 160, stroke: 8) - 156) < 0.000_001)
    // A stroke wider than the gauge never flips a label to the other side.
    #expect(abs(ScoreGaugeGeometry.footCenterX(forFraction: 0, radius: 4, stroke: 12)) < 0.000_001)
  }
}

@Suite struct ScoreGaugeMotionTests {
  @Test func firstScoreFillsFromZero() {
    let motion = ScoreGaugeMotion(from: nil, to: 79.8, reduceMotion: false)
    #expect(motion.change == .reveal && motion.animated && !motion.haptic)
  }

  @Test func riseFallAndSame() {
    let rise = ScoreGaugeMotion(from: 79.8, to: 83.0, reduceMotion: false)
    #expect(rise.change == .rise && rise.animated && rise.haptic)
    let fall = ScoreGaugeMotion(from: 83.0, to: 79.5, reduceMotion: false)
    #expect(fall.change == .fall && fall.animated && !fall.haptic)
    let same = ScoreGaugeMotion(from: 79.8, to: 79.8, reduceMotion: false)
    #expect(same.change == .none && !same.animated && !same.haptic)
    // Compared in tenths, as shown: a float remainder is not a change.
    #expect(ScoreGaugeMotion(from: 79.8, to: 79.80000001, reduceMotion: false).change == .none)
    #expect(ScoreGaugeMotion(from: 79.84, to: 79.86, reduceMotion: false).change == .rise)
  }

  @Test func tierChangeUpIsARise() {
    let motion = ScoreGaugeMotion(from: 79.8, to: 80.1, reduceMotion: false)
    #expect(motion.change == .rise && motion.haptic)
  }

  @Test func noScoreDrawsAnEmptyTrack() {
    #expect(ScoreGaugeMotion(from: nil, to: nil, reduceMotion: false) == ScoreGaugeMotion(from: 50, to: nil, reduceMotion: false))
    let none = ScoreGaugeMotion(from: nil, to: nil, reduceMotion: false)
    #expect(none.change == .none && !none.animated && !none.haptic)
  }

  @Test func reduceMotionDrawsAtOnceWithoutHaptic() {
    let reveal = ScoreGaugeMotion(from: nil, to: 79.8, reduceMotion: true)
    #expect(reveal.change == .reveal && !reveal.animated && !reveal.haptic)
    let rise = ScoreGaugeMotion(from: 79.8, to: 83, reduceMotion: true)
    #expect(rise.change == .rise && !rise.animated && !rise.haptic)
    let fall = ScoreGaugeMotion(from: 83, to: 79.8, reduceMotion: true)
    #expect(fall.change == .fall && !fall.animated && !fall.haptic)
  }
}
