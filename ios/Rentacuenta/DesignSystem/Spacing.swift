import CoreGraphics

/// The 4-point spacing scale from docs/design-system.md. Views use the semantic names below;
/// the raw scale is for design-system components.
enum Spacing {
  static let space1: CGFloat = 4
  static let space2: CGFloat = 8
  static let space3: CGFloat = 12
  static let space4: CGFloat = 16
  static let space6: CGFloat = 24
  static let space8: CGFloat = 32
  static let space12: CGFloat = 48

  /// Left and right margin of every screen. Fixed: it does not grow with Dynamic Type.
  static let screenMargin = space4
  static let sectionGap = space6
  static let sectionHeaderGap = space2
  static let cardPadding = space4
  static let cardGap = space3
  static let stackTight = space1
  static let stackRegular = space2
  static let fieldGap = space4
  static let inlineGap = space3
  static let buttonStackGap = space3

  /// Card padding grows with Dynamic Type but stops at `space6`: uncapped, it reaches about 50 pt
  /// at the largest accessibility size and takes a quarter of the screen width from the text.
  static func scaledCardPadding(_ scaled: CGFloat) -> CGFloat {
    min(scaled, space6)
  }
}
