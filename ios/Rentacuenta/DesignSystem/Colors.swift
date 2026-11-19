import RentacuentaCore
import SwiftUI

extension Color {
  /// Añil, from the AccentColor asset (with its dark-mode variant).
  static let brand = Color.accentColor
}

/// Status fills. Each keeps white text above 4.5:1 contrast. Use only for status,
/// and always next to a word: status is never shown by color alone.
enum StatusColor {
  static let paid = Color(hex: 0x1B7A3D)
  static let pending = Color(hex: 0x8A5A00)
  static let late = Color(hex: 0xB3261E)
  static let neutral = Color(hex: 0x55555F)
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
}

extension Color {
  init(hex: UInt32) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255)
  }
}
