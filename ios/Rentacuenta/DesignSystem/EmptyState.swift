import SwiftUI

/// The one empty-state layout, left-aligned on the flat canvas like the rest of the signed-in app:
/// a serif title with one line under it, then the ways forward as `ChoiceButton` rows. Used for
/// Inicio's choices, an empty Rentas, Nueva renta without a CLABE and a rental that ended.
struct EmptyState<Rows: View>: View {
  let title: String
  let message: String
  let identifier: String
  @ViewBuilder let rows: () -> Rows

  var body: some View {
    List {
      Section {
        LeadingHeader(title: title, message: message)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(identifier)
          .canvasBlock()
      }
      Section {
        rows()
      }
    }
    .canvasList()
  }
}

/// A row of an empty state: a `ChoiceRow` that is a button, with a divider under it.
struct ChoiceButton: View {
  let icon: IconName
  let title: String
  let detail: String
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ChoiceRow(icon: icon, title: title, detail: detail)
    }
    .accessibilityIdentifier(identifier)
    .canvasRows()
  }
}

/// A way forward: an icon on a quiet circle, the choice, one line, and a chevron.
struct ChoiceRow: View {
  let icon: IconName
  let title: String
  let detail: String

  var body: some View {
    HStack(spacing: Spacing.inlineGap) {
      Avatar(content: .icon(icon))
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(title).font(Typography.headline).foregroundStyle(Palette.ink)
        Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      IconImage(.chevronRight, size: Spacing.iconXSmall, relativeTo: .footnote)
        .foregroundStyle(Palette.inkTertiary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title). \(detail)")
    .accessibilityAddTraits(.isButton)
  }
}
