import RentacuentaCore
import SwiftUI

/// Bank account alias and masked CLABE with its status badge. At accessibility text sizes the
/// badge moves under the text.
struct BankAccountRow: View {
  let account: BankAccount

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.stackRegular))
      : AnyLayout(HStackLayout(spacing: Spacing.inlineGap))
    layout {
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        Text(account.alias).font(Typography.headline)
        Text("CLABE \(CLABE.masked(account.clabe))").font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      StatusBadge(text: account.status.label, tone: account.status.tone)
    }
    .accessibilityElement(children: .combine)
  }
}
