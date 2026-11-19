import SwiftUI

/// Left-aligned title and one short line, for a block on the canvas that introduces what follows
/// (the "Empieza a cobrar" setup).
struct LeadingHeader: View {
  let title: String
  var message: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      Text(title)
        .serifFont(Typography.title)
        .foregroundStyle(Palette.ink)
        .accessibilityAddTraits(.isHeader)
      if let message {
        Text(message)
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// A numbered setup step: the number (a checkmark once done), the step, and an optional quiet line.
struct SetupStepRow: View {
  let number: Int
  let title: String
  var detail: String?
  let done: Bool

  var body: some View {
    HStack(spacing: Spacing.inlineGap) {
      Avatar(content: done ? .symbol("checkmark") : .initials("\(number)"), filled: done)
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(title).font(Typography.headline).foregroundStyle(done ? Palette.inkSecondary : Palette.ink)
        if let detail {
          Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel([title, done ? "listo" : nil, detail].compactMap { $0 }.joined(separator: ", "))
  }
}
