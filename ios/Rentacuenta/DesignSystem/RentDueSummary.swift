import RentacuentaCore
import SwiftUI

/// The top of "Tu renta", left-aligned on the canvas like the Cobros total: a quiet title, the
/// amount as a large serif number, one status line and one detail line. Late is the only color;
/// a paid rent dims its status and adds a checkmark.
struct RentDueSummary: View {
  let title: String
  let amountCentavos: Int
  let status: String
  let detail: String
  var isLate = false
  var isPaid = false

  @ScaledMetric(relativeTo: .body) private var dot = Spacing.dotSize

  var body: some View {
    let amount = Money.short(centavos: amountCentavos)
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      Text(title)
        .font(Typography.eyebrow)
        .foregroundStyle(Palette.inkSecondary)
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(amount)
          .serifFont(Typography.hero)
          .foregroundStyle(Palette.ink)
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        HStack(spacing: Spacing.space2) {
          if isLate {
            Circle().fill(StatusColor.lateText).frame(width: dot, height: dot)
          }
          if isPaid {
            Image(systemName: "checkmark").font(Typography.body)
          }
          Text(status).font(Typography.body)
        }
        .foregroundStyle(isLate ? StatusColor.lateText : Palette.inkSecondary)
        Text(detail)
          .font(Typography.subheadline)
          .foregroundStyle(Palette.inkSecondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title). \(amount). \(status). \(detail)")
    .accessibilityIdentifier("inicio.rent")
  }
}

/// A way to start, on the choices screen: a symbol on a quiet circle, the choice, and one line.
struct ChoiceRow: View {
  let symbol: String
  let title: String
  let detail: String

  var body: some View {
    HStack(spacing: Spacing.inlineGap) {
      Avatar(content: .symbol(symbol))
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(title).font(Typography.headline).foregroundStyle(Palette.ink)
        Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right")
        .font(Typography.footnote)
        .foregroundStyle(Palette.inkTertiary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title). \(detail)")
    .accessibilityAddTraits(.isButton)
  }
}
