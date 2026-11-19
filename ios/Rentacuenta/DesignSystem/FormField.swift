import SwiftUI

/// Label, `stackRegular`, input (at least `inputHeight`), then optional help or errors after `stackTight`.
/// The visible label is hidden from VoiceOver because each control carries the same title.
struct FormField<Input: View, Footer: View>: View {
  let label: String
  var framed = true
  private let input: Input
  private let footer: Footer

  init(_ label: String, framed: Bool = true, @ViewBuilder input: () -> Input, @ViewBuilder footer: () -> Footer) {
    self.label = label
    self.framed = framed
    self.input = input()
    self.footer = footer()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      Text(label)
        .font(Typography.subheadline)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        if framed {
          input
            .padding(.vertical, Spacing.space2)
            .frame(maxWidth: .infinity, minHeight: Size.inputHeight, alignment: .leading)
            .padding(.horizontal, Spacing.space3)
            .background(
              Color(.secondarySystemGroupedBackground),
              in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        } else {
          input
        }
        footer
      }
    }
  }
}

extension FormField where Footer == EmptyView {
  init(_ label: String, framed: Bool = true, @ViewBuilder input: () -> Input) {
    self.init(label, framed: framed, input: input, footer: { EmptyView() })
  }
}

/// A group of form fields separated by `fieldGap`, with an optional header.
struct FormSection<Content: View>: View {
  let title: String?
  private let content: Content

  init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let title { SectionHeader(title: title, alignment: .leadingEdge) }
      VStack(alignment: .leading, spacing: Spacing.fieldGap) { content }
    }
  }
}

/// Help text under a field or section.
struct FieldHelp: View {
  let text: String

  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(Typography.footnote)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

struct ErrorText: View {
  let message: String?
  var identifier = "form.error"

  var body: some View {
    if let message {
      Label(message, systemImage: "exclamationmark.circle.fill")
        .font(Typography.footnote)
        .foregroundStyle(.red)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(identifier)
    }
  }
}
