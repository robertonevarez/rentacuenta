import SwiftUI

/// Centered title and message, `space.8` from the top, with an optional action after `sectionGap`.
struct EmptyState<Action: View>: View {
  let title: String
  let message: String
  private let action: Action?

  init(title: String, message: String, @ViewBuilder action: () -> Action) {
    self.title = title
    self.message = message
    self.action = action()
  }

  var body: some View {
    VStack(spacing: Spacing.sectionGap) {
      VStack(spacing: Spacing.stackRegular) {
        Text(title).font(Typography.title)
        Text(message).font(Typography.body).foregroundStyle(.secondary)
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)
      if let action { action }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, Spacing.space8)
    .accessibilityElement(children: .contain)
  }
}

extension EmptyState where Action == EmptyView {
  init(title: String, message: String) {
    self.title = title
    self.message = message
    self.action = nil
  }
}
