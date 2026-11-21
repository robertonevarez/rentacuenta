import RentacuentaCore
import SwiftUI
import UIKit

/// The top of "Puntaje", left-aligned on the canvas like the Cobros total: a quiet title, the
/// score as a large serif number out of 100, the tier and one detail line. The lender report
/// preview and the sample use it with their own title.
struct ScoreSummary: View {
  var title = "Tu puntaje"
  let score: String
  let tier: String
  let detail: String

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      Text(title)
        .font(Typography.eyebrow)
        .foregroundStyle(Palette.inkSecondary)
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
          Text(score)
            .serifFont(Typography.hero)
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
          Text("de 100")
            .font(Typography.subheadline)
            .foregroundStyle(Palette.inkSecondary)
        }
        Text(tier).font(Typography.headline).foregroundStyle(Palette.ink)
        Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title). \(score) de 100. \(tier). \(detail)")
    .accessibilityIdentifier("score.summary")
  }
}

/// A title, one quiet line and a status badge, for lender links and invites. At accessibility text
/// sizes the badge moves under the text.
struct StatusRow: View {
  let title: String
  let detail: String
  let badge: String
  let tone: BadgeTone

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.stackRegular))
      : AnyLayout(HStackLayout(spacing: Spacing.inlineGap))
    layout {
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(title).font(Typography.headline).foregroundStyle(Palette.ink)
        Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      StatusBadge(text: badge, tone: tone)
    }
    .accessibilityElement(children: .combine)
  }
}

/// A web link shown in full, small and selectable, so it can be read before it is shared.
struct LinkText: View {
  let url: String

  var body: some View {
    Text(url)
      .font(Typography.subheadline)
      .foregroundStyle(Palette.inkSecondary)
      .textSelection(.enabled)
      .lineLimit(2)
      .truncationMode(.middle)
      .accessibilityLabel("Enlace: \(url)")
  }
}

/// "Copiar enlace", which reads "Enlace copiado" for two seconds after it copies. The caller picks
/// the style (`buttonFont()` in a list, `secondaryActionStyle()` under a primary action).
struct CopyLinkButton: View {
  let url: String
  var identifier = "link.copy"
  @State private var copied = false

  var body: some View {
    Button {
      UIPasteboard.general.string = url
      copied = true
    } label: {
      Text(copied ? "Enlace copiado" : "Copiar enlace")
    }
    .sensoryFeedback(.success, trigger: copied) { _, new in new }
    .task(id: copied) {
      guard copied else { return }
      try? await Task.sleep(for: .seconds(2))
      copied = false
    }
    .accessibilityIdentifier(identifier)
  }
}
