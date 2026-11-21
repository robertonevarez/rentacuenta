import Foundation
import Testing

@testable import RentacuentaCore

@Suite struct ScoreGaugeMotionTests {
  @Test func firstScoreCountsUpFromZero() {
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

  @Test func noScoreDoesNotAnimate() {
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
