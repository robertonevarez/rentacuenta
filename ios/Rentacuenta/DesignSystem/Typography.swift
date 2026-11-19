import SwiftUI

/// Type roles, all Dynamic Type text styles.
enum Typography {
  static let display = Font.largeTitle.bold()
  static let headline = Font.headline
  static let body = Font.body
  static let subheadline = Font.subheadline
  static let footnote = Font.footnote
  static let badge = Font.subheadline.weight(.semibold)
  /// Amounts always use monospaced digits.
  static let amount = Font.headline.monospacedDigit()
}
