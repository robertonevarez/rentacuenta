import RentacuentaCore
import SwiftUI
import UIKit

/// The neutral monochrome palette from docs/design-system.md: black ink on white and neutral gray,
/// with no hue outside status and the primary blue. Every color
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
  /// Apple's button blue (#0071E3, as on apple.com), on shapes only: primary buttons, the canvas glow, the score chart, the component bars and the Cobros
  /// collected bar, the paid payment mark and the receipt wordmark; never on text in the app,
  /// status, text buttons or the app tint. One value in both schemes, deep enough for white labels (4.7:1);
  /// darker (#005BBF) with Increase Contrast.
  static let primary = Color("Primary")
  /// Text buttons in lists (`buttonFont()`), so an action never reads as plain text: Apple's link
  /// blue, #0066CC (5.6:1 on the canvas), and #2997FF in dark mode (6.6:1), darker and lighter with
  /// Increase Contrast. Never on shapes, status or the app tint.
  static let action = Color("Action")
  /// The marker stroke behind the chosen `TextTabs` word: the primary blue at 16%, 35% in dark mode
  /// so it still shows on the near-black canvas. A shape behind ink text, never text itself.
  static let tabMarker = Color("TabMarker")
  /// The glow at the bottom of the canvas (`CanvasBackground`): the primary at 12% in both color
  /// schemes.
  static let canvasGlow = Color("CanvasGlow")
  /// The glow's strength from the bottom edge up to `Spacing.canvasGlowHeight`, evenly spaced: a
  /// gentle S-curve that holds its strength above the tab bar and fades out with no visible edge.
  static let canvasGlowFalloff: [Double] = [1, 0.7, 0.4, 0.15, 0]
  /// The label and spinner of a primary button: white in both color schemes.
  static let onPrimary = Color("OnPrimary")
  static let separator = Color("Separator")
  /// The quiet fill: a question's field, avatar circles, unpaid bar segments and month dots.
  static let fill = Color("Fill")
  /// Validation and server errors. Always paired with an icon and a message.
  static let danger = Color("Danger")
  /// The soft fade under the score chart's line: the primary at low opacity at the line, clear at
  /// the base.
  static let chartFadeTop = primary.opacity(0.16)
  static let chartFadeBottom = primary.opacity(0)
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
  /// The wordmark at the top of the receipt, the primary blue on paper.
  static let primary = light("Primary")

  private static func light(_ name: String) -> UIColor {
    (UIColor(named: name) ?? .label).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
  }
}

extension Color {
  /// The app tint is the ink color, so system controls and prominent buttons are monochrome.
  static let brand = Color.accentColor
}

/// Status colors, for status text only (`StatusText`, the late dot): dark in light mode, pale in
/// dark mode, all above 4.5:1 on the canvas. Always on or next to a word: status is never shown by
/// color alone.
enum StatusColor {
  static let paidText = Color("StatusPaidText")
  static let pendingText = Color("StatusPendingText")
  static let lateText = Color("StatusLateText")
  static let neutralText = Color("StatusNeutralText")
}

extension StatusTone {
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
