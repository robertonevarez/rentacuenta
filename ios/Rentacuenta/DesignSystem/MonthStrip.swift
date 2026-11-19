import RentacuentaCore
import SwiftUI

/// Twelve dots, oldest month first, with the month's initial under each: ink when paid, the late
/// status color when it went unpaid past grace, an ink ring while due, and the quiet fill when
/// there was no charge. The summary line under it carries the meaning in words.
struct MonthStrip: View {
  let months: [RentalDetailViewModel.Month]
  let summary: String?

  @ScaledMetric(relativeTo: .body) private var dot = Spacing.monthDotSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      HStack(spacing: 0) {
        ForEach(months) { month in
          VStack(spacing: Spacing.stackRegular) {
            marker(month.state).frame(width: dot, height: dot)
            Text(month.initial)
              .font(Typography.footnote)
              .foregroundStyle(Palette.inkSecondary)
          }
          .frame(maxWidth: .infinity)
        }
      }
      Text(summary ?? "Sin cobros todavía.")
        .font(Typography.subheadline)
        .foregroundStyle(Palette.inkSecondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Últimos 12 meses. \(summary ?? "Sin cobros todavía.")")
    .accessibilityIdentifier("rental.months")
  }

  @ViewBuilder private func marker(_ state: RentalDetailViewModel.MonthState) -> some View {
    switch state {
    case .paid: Circle().fill(Palette.ink)
    case .late: Circle().fill(StatusColor.lateText)
    case .pending: Circle().strokeBorder(Palette.ink, lineWidth: Spacing.ringWidth)
    case .none: Circle().fill(Palette.fill)
    }
  }
}
