import SwiftUI

/// A quiet line under a field or a section ("Cobrarás $12,500 cada mes.", "CoDi® valida tu cuenta en
/// hasta 5 días hábiles."): footnote, secondary ink. Errors use `ErrorText`, at the same size.
struct HelpText: View {
  let text: String

  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(Typography.footnote)
      .foregroundStyle(Palette.inkSecondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// The lines under a question's field or a section, stacked with the regular gap.
struct FooterStack<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      content()
    }
  }
}
