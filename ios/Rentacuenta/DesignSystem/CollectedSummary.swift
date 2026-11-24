import RentacuentaCore
import SwiftUI

/// The top of Cobros, left-aligned on the canvas: the month, what has come in as a large serif
/// number, the month's total under it, and a bar with one segment per rent that fills as each is
/// paid. The number counts up and the segment fills when a payment arrives live. A Historial month
/// drops the eyebrow (its title names the month), and Historial's year total ("Cobrado en 2026",
/// "de $X") has no bar.
struct CollectedSummary: View {
  /// The eyebrow: the month on Cobros, "Cobrado en 2026" on Historial; nil draws none.
  let month: String?
  let paidCentavos: Int
  let totalCentavos: Int
  /// One per charge, paid first; nil draws no bar.
  let segments: [Bool]?
  /// The words before the total under the amount: "cobrado de", or "de" when the eyebrow already
  /// says "Cobrado".
  var totalPrefix = "cobrado de"
  var identifier = "cobros.summary"

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let paid = Money.short(centavos: paidCentavos)
    let total = Money.short(centavos: totalCentavos)
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      if let month {
        Text(month)
          .font(Typography.eyebrow)
          .foregroundStyle(Palette.inkSecondary)
      }
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(paid)
          .serifFont(Typography.hero)
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText(value: Double(paidCentavos)))
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        Text("\(totalPrefix) \(total)")
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
          .monospacedDigit()
      }
      if let segments { SegmentedBar(segments: segments) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: paidCentavos)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText(paid: paid, total: total))
    .accessibilityIdentifier(identifier)
  }

  private func accessibilityText(paid: String, total: String) -> String {
    let amounts = totalPrefix == "cobrado de" ? "Cobrado \(paid) de \(total)" : "\(paid) \(totalPrefix) \(total)"
    return month.map { "\($0). \(amounts)" } ?? amounts
  }
}
/// One capsule per rent: primary blue when paid, the quiet fill when not. Paid segments come first.
struct SegmentedBar: View {
  let segments: [Bool]

  var body: some View {
    HStack(spacing: Spacing.space1) {
      if segments.isEmpty {
        Capsule().fill(Palette.fill)
      }
      ForEach(Array(segments.enumerated()), id: \.offset) { _, paid in
        Capsule().fill(paid ? Palette.primary : Palette.fill)
      }
    }
    .frame(height: Spacing.barHeight)
    .padding(.top, Spacing.stackRegular)
    .accessibilityHidden(true)
  }
}
