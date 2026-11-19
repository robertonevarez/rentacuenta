import SwiftUI

/// A quiet section header on the canvas ("Por cobrar", "Pagado"): eyebrow type, secondary ink.
struct SectionLabel: View {
  let text: String

  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(Typography.eyebrow)
      .foregroundStyle(Palette.inkSecondary)
      .accessibilityAddTraits(.isHeader)
  }
}
