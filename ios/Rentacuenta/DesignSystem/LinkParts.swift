import RentacuentaCore
import SwiftUI
import UIKit

/// The score at the top of the lender report preview, left-aligned like the web report: a quiet
/// title, the score as a large serif number out of 100, the tier and the tier sentence.
struct ScoreSummary: View {
  var title = "Puntaje de renta"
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
    .accessibilityIdentifier("report.summary")
  }
}

/// A title over its status and detail ("Activo · Vence el 12 dic"), for lender links, invites and
/// report months: two levels, no status column, so it wraps the same at every text size.
struct StatusRow: View {
  let title: String
  let detail: String
  let status: String
  let tone: StatusTone

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackTight) {
      Text(title).font(Typography.headline).foregroundStyle(Palette.ink)
      StatusLine(status: status, tone: tone, detail: detail)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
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

/// "Copiar enlace", which reads "Enlace copiado" for two seconds after it copies, with the confirm
/// tap. The caller picks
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
    .haptic(trigger: copied) { _, new in new ? .confirm : nil }
    .task(id: copied) {
      guard copied else { return }
      try? await Task.sleep(for: .seconds(2))
      copied = false
    }
    .accessibilityIdentifier(identifier)
  }
}
