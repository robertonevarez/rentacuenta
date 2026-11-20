import SwiftUI

/// Centered title and one short line at the top of a question step (sign-in and every add flow),
/// which has no visible navigation title. Sits on the canvas, not in a card.
struct ScreenHeader: View {
  let title: String
  var message: String?
  var titleFont = Typography.display

  var body: some View {
    VStack(spacing: Spacing.stackRegular) {
      Text(title)
        .serifFont(titleFont)
        .foregroundStyle(Palette.ink)
        .accessibilityAddTraits(.isHeader)
      if let message {
        Text(message)
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .fixedSize(horizontal: false, vertical: true)
  }
}
