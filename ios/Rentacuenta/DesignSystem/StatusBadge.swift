import RentacuentaCore
import SwiftUI

/// Status word on a tinted capsule with the shared bevel. The word always carries the meaning, not
/// the color.
struct StatusBadge: View {
  let text: String
  let tone: BadgeTone

  var body: some View {
    Text(text)
      .font(Typography.badge)
      .foregroundStyle(tone.foreground)
      .padding(.horizontal, Spacing.space2)
      .padding(.vertical, Spacing.space1)
      .background(tone.fill, in: Capsule())
      .overlay { Bevel(shape: Capsule()) }
      .fixedSize()
  }
}
