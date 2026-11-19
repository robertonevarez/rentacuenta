import RentacuentaCore
import SwiftUI

/// The neutral monochrome palette from docs/design-system.md: black ink on white and neutral gray,
/// with no hue outside status. Every color
/// lives in the asset catalog with a dark variant, so screens never pick a raw color.
enum Palette {
  /// Screen background: neutral light gray in light mode, near-black in dark mode.
  static let background = Color("Background")
  /// The flat canvas of the main tabs: white in light mode, near-black in dark mode.
  static let canvas = Color("Canvas")
  /// List and form rows on top of `background`.
  static let rowBackground = Color("SecondaryBackground")
  /// Primary text and the app tint (same values as the AccentColor asset).
  static let ink = Color("Ink")
  static let inkSecondary = Color("InkSecondary")
  /// Decorative only (progress track, faint glyphs); below 4.5:1, so never for text that matters.
  static let inkTertiary = Color("InkTertiary")
  /// Text and symbols on an ink fill, such as the label of a prominent button.
  static let onInk = Color("OnInk")
  static let separator = Color("Separator")
  static let fill = Color("Fill")
  /// Validation and server errors. Always paired with a symbol and a message.
  static let danger = Color("Danger")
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
