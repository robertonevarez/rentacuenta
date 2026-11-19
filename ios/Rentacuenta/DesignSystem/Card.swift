import SwiftUI

/// Grouped-background container with `cardPadding` on every side and `radius.md` continuous corners.
struct Card<Content: View>: View {
  private let spacing: CGFloat
  private let content: Content
  @ScaledMetric(relativeTo: .body) private var scaledPadding = Spacing.cardPadding

  init(spacing: CGFloat = Spacing.stackTight, @ViewBuilder content: () -> Content) {
    self.spacing = spacing
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) { content }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Spacing.scaledCardPadding(scaledPadding))
      .background(
        Color(.secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
  }
}

/// A card with `footnote` text, for notices and disclaimers.
struct InfoBox: View {
  let text: String
  var systemImage: String?

  init(_ text: String, systemImage: String? = nil) {
    self.text = text
    self.systemImage = systemImage
  }

  var body: some View {
    Card {
      Group {
        if let systemImage {
          Label(text, systemImage: systemImage)
        } else {
          Text(text)
        }
      }
      .font(Typography.footnote)
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Section title above cards, aligned with the card content, with `sectionHeaderGap` below.
struct SectionHeader: View {
  enum Alignment { case cardContent, leadingEdge }

  let title: String
  var alignment: Alignment = .cardContent
  @ScaledMetric(relativeTo: .body) private var cardInset = Spacing.cardPadding

  var body: some View {
    Text(title)
      .font(Typography.subheadline)
      .foregroundStyle(.secondary)
      .padding(.leading, alignment == .cardContent ? Spacing.scaledCardPadding(cardInset) : 0)
      .padding(.bottom, Spacing.sectionHeaderGap)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityAddTraits(.isHeader)
  }
}

/// A screen section: optional header, then cards separated by `cardGap`.
struct CardSection<Content: View>: View {
  let title: String?
  private let content: Content

  init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let title { SectionHeader(title: title) }
      VStack(alignment: .leading, spacing: Spacing.cardGap) { content }
    }
  }
}
