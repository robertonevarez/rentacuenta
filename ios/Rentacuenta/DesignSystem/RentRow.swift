import RentacuentaCore
import SwiftUI

/// Name, unit and due date on the leading side; amount and status badge on the trailing side.
/// At accessibility text sizes the two blocks stack vertically.
struct RentRow: View {
  let name: String
  let unit: String
  let detail: String
  let amount: String
  let badge: String
  let tone: BadgeTone

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var inlineGap = Spacing.inlineGap
  @ScaledMetric(relativeTo: .body) private var stackRegular = Spacing.stackRegular

  var body: some View {
    let stacked = dynamicTypeSize.isAccessibilitySize
    let layout =
      stacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: stackRegular))
      : AnyLayout(HStackLayout(alignment: .center, spacing: inlineGap))
    layout {
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(name).font(Typography.headline)
        Text(unit).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
        Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      VStack(alignment: stacked ? .leading : .trailing, spacing: Spacing.stackTight) {
        Text(amount).font(Typography.amount)
        StatusBadge(text: badge, tone: tone)
      }
    }
    .accessibilityElement(children: .combine)
  }
}
