import SwiftUI

/// The title of an empty state, for the label of `ContentUnavailableView`. It is its own symbol and
/// text, not a `Label`: the container styles a Label's title (bold system type) closer to the text
/// than any modifier on the Label, so a serif set there renders bold. Here the serif sits on the
/// text itself and wins.
struct EmptyStateLabel: View {
  let title: String
  let systemImage: String

  var body: some View {
    VStack(spacing: Spacing.stackRegular) {
      Image(systemName: systemImage)
        .serifFont(Typography.display)
        .foregroundStyle(Palette.inkSecondary)
        .accessibilityHidden(true)
      Text(title)
        .serifFont(Typography.title)
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.center)
        .accessibilityAddTraits(.isHeader)
    }
  }
}
