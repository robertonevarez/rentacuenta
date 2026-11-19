import SwiftUI

/// Centered title and one short line at the top of a screen that has no large navigation title
/// (login, sign-up, the account sheet). Sits on the screen background, not in a card.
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
