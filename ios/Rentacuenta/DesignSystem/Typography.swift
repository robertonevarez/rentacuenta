import SwiftUI

/// Type roles. All are Dynamic Type text styles except `welcomeSymbol`.
enum Typography {
  static let display = Font.largeTitle.bold()
  static let title = Font.title2.bold()
  static let headline = Font.headline
  static let body = Font.body
  static let subheadline = Font.subheadline
  static let footnote = Font.footnote
  static let badge = Font.subheadline.weight(.semibold)
  /// Amounts always use monospaced digits.
  static let amount = Font.headline.monospacedDigit()
  static let welcomeSymbol = Font.system(size: Size.iconLarge)
}
