import CoreGraphics

/// Spacing for the inside of our own views (rent row, status badge, welcome hero), from the
/// 4-point scale in docs/design-system.md. Lists, forms, sheets, toolbars and buttons take their
/// margins, insets and section spacing from the system, so nothing here applies to them.
enum Spacing {
  static let space1: CGFloat = 4
  static let space2: CGFloat = 8
  static let space3: CGFloat = 12
  static let space4: CGFloat = 16
  static let space6: CGFloat = 24

  /// Corner radius of our own cards (the welcome hero), matching `radius.md` on the web. System
  /// containers keep their own radii.
  static let cardRadius: CGFloat = 16

  /// Between lines of one text block (name, unit, due date).
  static let stackTight = space1
  /// Between a block and the line that follows it, or rows of a stacked layout.
  static let stackRegular = space2
  /// Between side-by-side elements in a custom row (text block and amount).
  static let inlineGap = space3
  /// Between stacked buttons outside a list.
  static let buttonStackGap = space3
  /// Between the blocks of a custom screen layout (the welcome hero).
  static let sectionGap = space6
}
