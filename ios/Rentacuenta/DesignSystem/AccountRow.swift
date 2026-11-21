import SwiftUI

/// Someone to sign in as, in "¿Con qué cuenta entras?": initials, the name, one detail line
/// ("Inquilina · Depto 3") and the celular at the trailing edge, which gives way to a spinner while
/// that account signs in, so the row keeps its size. At accessibility text sizes the celular moves
/// under the text.
struct AccountRow: View {
  let name: String
  let detail: String
  let phone: String
  var isWorking = false

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .center, spacing: Spacing.inlineGap) {
      Avatar(content: .initials(Avatar.initials(of: name)))
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.stackRegular))
        : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.inlineGap))
      layout {
        VStack(alignment: .leading, spacing: Spacing.stackTight) {
          Text(name).font(Typography.headline).foregroundStyle(Palette.ink)
          Text(detail).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Text(phone)
          .font(Typography.subheadline)
          .monospacedDigit()
          .foregroundStyle(Palette.inkSecondary)
          .opacity(isWorking ? 0 : 1)
          .overlay {
            if isWorking { ProgressView().controlSize(.small) }
          }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(name), \(detail), \(phone)")
    .accessibilityValue(isWorking ? "Cargando" : "")
  }
}
