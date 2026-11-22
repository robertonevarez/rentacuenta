import RentacuentaCore
import SwiftUI
import UIKit

/// The neutral monochrome palette from docs/design-system.md: black ink on white and neutral gray,
/// with no hue outside status and the primary buttons' cyan. Every color
/// lives in the asset catalog with a dark variant, so screens never pick a raw color.
enum Palette {
  /// The one surface of every screen: white in light mode, near-black in dark mode.
  static let canvas = Color("Canvas")
  /// Primary text and the app tint (same values as the AccentColor asset).
  static let ink = Color("Ink")
  static let inkSecondary = Color("InkSecondary")
  /// Decorative only (progress track, faint glyphs); below 4.5:1, so never for text that matters.
  static let inkTertiary = Color("InkTertiary")
  /// Text and symbols on an ink fill, such as the paid check and filled avatars.
  static let onInk = Color("OnInk")
  /// The brand cyan, deep enough for white labels at 4.5:1 or more (a lighter cyan would fail),
  /// only on primary buttons; never on text, status or the app tint. One value in both schemes.
  static let primary = Color("Primary")
  /// The label and spinner of a primary button: white in both color schemes.
  static let onPrimary = Color("OnPrimary")
  /// The soft glow under an enabled primary button, so the cyan reads as lit rather than flat.
  static let primaryGlow = primary.opacity(0.45)
  static let separator = Color("Separator")
  /// The quiet fill: a question's field, avatar circles, unpaid bar segments and month dots.
  static let fill = Color("Fill")
  /// Validation and server errors. Always paired with an icon and a message.
  static let danger = Color("Danger")
  /// The soft fade under the score chart's line: ink at low opacity at the line, clear at the base.
  static let chartFadeTop = ink.opacity(0.12)
  static let chartFadeBottom = ink.opacity(0)
  /// The bevel on buttons and badges (`Bevel`): light from above, the same in both color schemes.
  static let bevelHighlight = Color(white: 1, opacity: 0.5)
  static let bevelShade = Color(white: 0, opacity: 0.22)
  /// A disabled glass button.
  static let disabledOpacity = 0.4
}

/// The palette for the printed receipt: always the light variants, since paper has no dark mode.
enum PrintPalette {
  static let ink = light("Ink")
  static let inkSecondary = light("InkSecondary")
  static let separator = light("Separator")

  private static func light(_ name: String) -> UIColor {
    (UIColor(named: name) ?? .label).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
  }
}

extension Color {
  /// The app tint is the ink color, so system controls and prominent buttons are monochrome.
  static let brand = Color.accentColor
}

/// Status is the only color in the app. Each badge is a pale fill with dark text (light mode) or a
/// deep fill with pale text (dark mode), all above 4.5:1. Use only for status, and always next to
/// a word: status is never shown by color alone.
enum StatusColor {
  static let paid = Color("StatusPaidFill")
  static let paidText = Color("StatusPaidText")
  static let pending = Color("StatusPendingFill")
  static let pendingText = Color("StatusPendingText")
  static let late = Color("StatusLateFill")
  static let lateText = Color("StatusLateText")
  static let neutral = Color("StatusNeutralFill")
  static let neutralText = Color("StatusNeutralText")
}

extension BadgeTone {
  var fill: Color {
    switch self {
    case .success: return StatusColor.paid
    case .warning: return StatusColor.pending
    case .danger: return StatusColor.late
    case .neutral: return StatusColor.neutral
    }
  }

  /// Text and symbols in this status, on `fill` or on a row background.
  var foreground: Color {
    switch self {
    case .success: return StatusColor.paidText
    case .warning: return StatusColor.pendingText
    case .danger: return StatusColor.lateText
    case .neutral: return StatusColor.neutralText
    }
  }
}
