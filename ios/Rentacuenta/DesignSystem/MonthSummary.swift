import RentacuentaCore
import SwiftUI

/// The top of Cobros: the month, the collected amount as a large serif number, and a quiet
/// progress line. Sits on the screen background, not in a card.
struct MonthSummary: View {
  let month: String
  let paidCentavos: Int
  let totalCentavos: Int

  var body: some View {
    let paid = Money.format(centavos: paidCentavos)
    let total = Money.format(centavos: totalCentavos)
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      Text(month)
        .font(Typography.eyebrow)
        .foregroundStyle(Palette.inkSecondary)
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(paid)
          .font(Typography.hero)
          .foregroundStyle(Palette.ink)
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        Text("cobrado de \(total)")
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
          .monospacedDigit()
      }
      ProgressView(value: Double(paidCentavos), total: Double(max(totalCentavos, 1)))
        .tint(Palette.ink)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(month). Cobrado \(paid) de \(total)")
    .accessibilityIdentifier("cobros.summary")
  }
}
