import SwiftUI

/// Scrolling screen body on the grouped background: fixed `screenMargin` at the sides and
/// `sectionGap` between the sections it contains.
struct ScreenContainer<Content: View>: View {
  private let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.sectionGap) { content }
        .frame(maxWidth: Size.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.top, Spacing.space2)
        .padding(.bottom, Spacing.sectionGap)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(Color(.systemGroupedBackground))
  }
}
