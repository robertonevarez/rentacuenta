import SwiftUI

/// The centered middle of a sheet that asks for one thing (Avisos): the icon on a quiet circle like
/// `PaymentMark`, a serif title and one line in secondary ink.
struct FeatureIntro: View {
  let icon: IconName
  let title: String
  let message: String
  @ScaledMetric(relativeTo: .largeTitle) private var size = Spacing.paymentMarkSize

  var body: some View {
    VStack(spacing: Spacing.sectionGap) {
      ZStack {
        Circle().fill(Palette.fill)
        IconImage(icon, size: Spacing.paymentMarkIcon, relativeTo: .largeTitle)
          .foregroundStyle(Palette.ink)
      }
      .frame(width: size, height: size)
      .accessibilityHidden(true)
      VStack(spacing: Spacing.stackRegular) {
        Text(title)
          .serifFont(Typography.title)
          .foregroundStyle(Palette.ink)
          .accessibilityAddTraits(.isHeader)
        Text(message)
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity)
  }
}
