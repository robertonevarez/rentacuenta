import RentacuentaCore
import SwiftUI

/// Initials (or an icon) on a quiet circle, at the leading edge of ledger and setup rows.
struct Avatar: View {
  enum Content {
    case initials(String)
    case icon(IconName)
  }

  let content: Content
  var filled = false

  @ScaledMetric(relativeTo: .body) private var size = Spacing.avatarSize

  var body: some View {
    ZStack {
      Circle().fill(filled ? Palette.ink : Palette.fill)
      switch content {
      case .initials(let text):
        Text(text).font(Typography.eyebrow)
      case .icon(let name):
        IconImage(name)
      }
    }
    .foregroundStyle(filled ? Palette.onInk : Palette.ink)
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  /// "Ana López" -> "AL"; one word gives one letter.
  static func initials(of name: String) -> String {
    name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased(with: Money.locale) }.joined()
  }
}

/// One line of the ledger: initials, name, one quiet detail line, and the amount at the trailing
/// edge. Late is the only state with color: a dot and the detail line in the late status color.
/// Paid rows dim the amount and add a checkmark. At accessibility text sizes the amount moves under
/// the text.
struct LedgerRow: View {
  let name: String
  let detail: String
  let amount: String
  var isLate = false
  var isPaid = false
  /// Off for rows that are not a person, such as a month in a rental's payments.
  var showsAvatar = true

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .subheadline) private var dot = Spacing.dotSize

  var body: some View {
    HStack(alignment: .center, spacing: Spacing.inlineGap) {
      if showsAvatar { Avatar(content: .initials(Avatar.initials(of: name))) }
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.stackRegular))
        : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.inlineGap))
      layout {
        VStack(alignment: .leading, spacing: Spacing.stackTight) {
          Text(name).font(Typography.headline).foregroundStyle(Palette.ink)
          HStack(spacing: Spacing.space2) {
            if isLate {
              Circle().fill(StatusColor.lateText).frame(width: dot, height: dot)
            }
            Text(detail)
              .font(Typography.subheadline)
              .foregroundStyle(isLate ? StatusColor.lateText : Palette.inkSecondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: Spacing.space1) {
          if isPaid { IconImage(.check, size: Spacing.iconXSmall, relativeTo: .subheadline) }
          Text(amount).font(Typography.amount)
        }
        .foregroundStyle(isPaid ? Palette.inkSecondary : Palette.ink)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel([name, detail, amount, isPaid && !detail.localizedCaseInsensitiveContains("pagad") ? "Pagado" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
  }
}
