import SwiftUI
import UIKit

/// Font families bundled in `Fonts/` and registered through `UIAppFonts` (see project.yml).
/// Allo (OFL 1.1) is the interface and reading face; Lora (OFL 1.1) is the display serif.
/// Names were read from the font files: Allo ships static faces at roundness 50 (PostScript
/// `Allo-Regular`, `Allo-Medium`; heavier faces are left out because no text is above 500); Lora is one variable file (family `Lora`)
/// whose weight axis Core Text drives from the weight trait.
enum FontFamily {
  static let alloRegular = "Allo-Regular"
  static let alloMedium = "Allo-Medium"
  static let lora = "Lora"
}

/// Type roles. Each one is a custom font sized at Apple's default ("Large") point size for its text
/// style and scaled with `relativeTo:`, so Dynamic Type still scales every role.
enum Typography {
  /// Every Lora role (display, title, hero and the navigation titles) is medium, 500.
  static let display = Font.custom(FontFamily.lora, size: 34, relativeTo: .largeTitle).weight(.medium)
  static let title = Font.custom(FontFamily.lora, size: 22, relativeTo: .title2).weight(.medium)
  /// The month's collected total on Cobros, larger than the navigation title so the number leads.
  /// A single figure with no column to line up with, so it keeps Lora's proportional numerals.
  static let hero = Font.custom(FontFamily.lora, size: 48, relativeTo: .largeTitle).weight(.medium)
  /// The score at the center of Puntaje, larger than the Cobros total. Lora's proportional numerals,
  /// tightened by `scoreHeroTracking`: at 64 pt the default spacing reads loose.
  static let scoreHero = Font.custom(FontFamily.lora, size: 64, relativeTo: .largeTitle).weight(.medium)
  /// About -2.5% of the size; scaled with Dynamic Type where it is applied.
  static let scoreHeroTracking: CGFloat = -1.6
  /// Allo medium, so no sans text is heavier than the Lora headings.
  static let headline = Font.custom(FontFamily.alloMedium, size: 17, relativeTo: .headline)
  static let body = Font.custom(FontFamily.alloRegular, size: 17, relativeTo: .body)
  /// The words of `TextTabs`: Allo medium at the title size, the same weight chosen or not so the
  /// words never shift when the selection moves.
  static let tab = Font.custom(FontFamily.alloMedium, size: 22, relativeTo: .title2)
  static let subheadline = Font.custom(FontFamily.alloRegular, size: 15, relativeTo: .subheadline)
  static let footnote = Font.custom(FontFamily.alloRegular, size: 13, relativeTo: .footnote)
  static let eyebrow = Font.custom(FontFamily.alloMedium, size: 13, relativeTo: .footnote)
  /// A status in words ("Pagado", "Activo"), colored by its tone (`StatusText`).
  static let status = Font.custom(FontFamily.alloMedium, size: 15, relativeTo: .subheadline)
  /// Every button label, on every style: Allo Medium at the body size. No button is semibold.
  static let button = Font.custom(FontFamily.alloMedium, size: 17, relativeTo: .body)
  /// Amounts always use monospaced digits (Allo's `tnum` tabular figures).
  static let amount = Font.custom(FontFamily.alloMedium, size: 17, relativeTo: .headline).monospacedDigit()
}

/// Fixed sizes for the printed receipt (ReceiptPDF), which doesn't follow Dynamic Type. Same faces
/// and weights as the screen roles: Lora medium for headings, Allo for the rest.
enum PrintTypography {
  static let wordmark = serif(15)
  static let title = serif(28)
  static let amount = serif(36)
  static let body = allo(FontFamily.alloRegular, 13)
  static let label = allo(FontFamily.alloRegular, 11)
  static let value = allo(FontFamily.alloMedium, 13)

  private static func serif(_ size: CGFloat) -> UIFont {
    let descriptor = UIFontDescriptor(fontAttributes: [
      .family: FontFamily.lora,
      .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.medium],
    ])
    return UIFont(descriptor: descriptor, size: size)
  }

  private static func allo(_ name: String, _ size: CGFloat) -> UIFont {
    UIFont(name: name, size: size) ?? .systemFont(ofSize: size)
  }
}

extension View {
  /// Applies a Lora role (display, title, hero) and pins the weight at medium. The extra
  /// `fontWeight` sits closest to the text, so a container that bolds through the environment can't
  /// push the serif to 700: Core Text maps a bold request on the variable Lora file straight to its
  /// 700 instance. Apply it to a `Text`, not a `Label`: a label style styles the title inside the
  /// Label, closer than this (why empty states use `EmptyState`, not `ContentUnavailableView`).
  func serifFont(_ font: Font) -> some View {
    self.font(font).fontWeight(.medium)
  }
}

/// Fonts for UIKit-drawn system chrome. SwiftUI has no font modifier for `navigationTitle` in the
/// iOS 27.2 SDK, so the appearance proxies set the title fonts while the bars keep their system
/// Liquid Glass. `UIFontMetrics` scales them with the Dynamic Type size at launch.
enum SystemChromeStyle {
  @MainActor
  static func apply() {
    let ink = UIColor(named: "Ink") ?? .label
    let bar = UINavigationBar.appearance()
    bar.largeTitleTextAttributes = [.font: lora(34, weight: .medium, style: .largeTitle), .foregroundColor: ink]
    bar.titleTextAttributes = [.font: lora(17, weight: .medium, style: .headline), .foregroundColor: ink]

    // Bar buttons drawn by UIKit (text toolbar items, the back button) get Allo Medium here as well,
    // in case SwiftUI's font on the toolbar item does not reach the bridged bar button.
    let barButtonFont = allo(FontFamily.alloMedium, 17, style: .body)
    for state in [UIControl.State.normal, .highlighted, .disabled] {
      UIBarButtonItem.appearance().setTitleTextAttributes([.font: barButtonFont], for: state)
    }

    let tabFont = allo(FontFamily.alloMedium, 10, style: .caption2)
    for state in [UIControl.State.normal, .selected] {
      UITabBarItem.appearance().setTitleTextAttributes([.font: tabFont], for: state)
    }

    let segmented = UISegmentedControl.appearance()
    let segmentFont = allo(FontFamily.alloMedium, 13, style: .footnote)
    segmented.setTitleTextAttributes([.font: segmentFont], for: .normal)
    segmented.setTitleTextAttributes([.font: segmentFont], for: .selected)
  }

  private static func lora(_ size: CGFloat, weight: UIFont.Weight, style: UIFont.TextStyle) -> UIFont {
    let descriptor = UIFontDescriptor(fontAttributes: [
      .family: FontFamily.lora,
      .traits: [UIFontDescriptor.TraitKey.weight: weight],
    ])
    return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: size))
  }

  private static func allo(_ name: String, _ size: CGFloat, style: UIFont.TextStyle) -> UIFont {
    let font = UIFont(name: name, size: size) ?? .preferredFont(forTextStyle: style)
    return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
  }
}
