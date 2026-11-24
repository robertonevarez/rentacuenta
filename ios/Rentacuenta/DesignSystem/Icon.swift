import SwiftUI

/// The app's icons: sketchyicons glyphs (https://sketchyicons.com), copied into
/// Assets.xcassets/Icons by ios/scripts/sync-icons.sh as template images, so they take the
/// foreground color. SF Symbols are not used, so every icon is drawn with the same hand.
enum IconName: String {
  case banknote, bell, check, house, info, landmark, plus
  case building = "building-2"
  case chartLine = "chart-line"
  case chevronRight = "chevron-right"
  case circleAlert = "circle-alert"
  case circleUser = "circle-user"
  case fileText = "file-text"
  case userPlus = "user-plus"
  case qrCode = "qr-code"
  case smartphone
}

/// An icon inside our own views, scaled with Dynamic Type along with the text style beside it.
/// Tab bars, toolbars and menus take the name instead (`Label(_:image:)`, `Tab(_:image:)`) and
/// draw the glyph at its own 24 pt.
struct IconImage: View {
  let name: IconName
  @ScaledMetric private var size: CGFloat

  init(_ name: IconName, size: CGFloat = Spacing.iconSmall, relativeTo style: Font.TextStyle = .body) {
    self.name = name
    _size = ScaledMetric(wrappedValue: size, relativeTo: style)
  }

  var body: some View {
    Image(name.rawValue)
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}
