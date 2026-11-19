import SwiftUI

/// A validation or server error, in the danger color with an icon so it does not rely on color
/// alone. Usually placed in a `Form` section footer.
struct ErrorText: View {
  let message: String?
  var identifier = "form.error"

  var body: some View {
    if let message {
      Label {
        Text(message)
      } icon: {
        IconImage(.circleAlert, size: Spacing.iconXSmall, relativeTo: .footnote)
      }
        .font(Typography.footnote)
        .foregroundStyle(Palette.danger)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(identifier)
    }
  }
}
