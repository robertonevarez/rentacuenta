import SwiftUI

/// A tab of `TextTabs`: its word, and the key that ends its accessibility identifier
/// ("inicio.tabs.month").
protocol TextTab: Hashable {
  var title: String { get }
  var key: String { get }
}

/// Two or three words in the `title` serif at the top of a long screen, the chosen one in ink and
/// the others in secondary ink, with no box, pill or underline. Tapping a word switches what the list
/// under it shows. Place it as the first row of a canvas list (`canvasBlock()`), so it scrolls with
/// the content under the large title.
struct TextTabs<Tab: TextTab>: View {
  @Binding var selection: Tab
  let tabs: [Tab]
  let identifier: String
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // At the largest text sizes the words stack instead of shrinking past legibility.
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.textTabGap) { words(lineLimit: 1) }
        .frame(maxWidth: .infinity, alignment: .leading)
      VStack(alignment: .leading, spacing: 0) { words(lineLimit: nil) }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selection)
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isTabBar)
    .accessibilityIdentifier(identifier)
  }

  private func words(lineLimit: Int?) -> some View {
    ForEach(tabs, id: \.self) { tab in
      let isSelected = tab == selection
      Button { selection = tab } label: {
        Text(tab.title)
          .serifFont(Typography.title)
          .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
          .lineLimit(lineLimit)
          .frame(minHeight: Spacing.minTapTarget)
          .contentShape(Rectangle())
      }
      // Plain, so each word is its own target inside a list row and keeps its ink color.
      .buttonStyle(.plain)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
      .accessibilityIdentifier("\(identifier).\(tab.key)")
    }
  }
}
