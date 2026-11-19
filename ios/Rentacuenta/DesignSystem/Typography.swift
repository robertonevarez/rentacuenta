import SwiftUI
import UIKit

/// Font families bundled in `Fonts/` and registered through `UIAppFonts` (see project.yml).
/// Allo (OFL 1.1) is the interface and reading face; Lora (OFL 1.1) is the display serif.
/// Names were read from the font files: Allo ships static faces at roundness 50 (PostScript
/// `Allo-Regular`, `Allo-Medium`, `Allo-SemiBold`); Lora is one variable file (family `Lora`)
/// whose weight axis Core Text drives from the weight trait.
enum FontFamily {
  static let alloRegular = "Allo-Regular"
  static let alloMedium = "Allo-Medium"
  static let alloSemiBold = "Allo-SemiBold"
  static let lora = "Lora"
}

/// Type roles. Each one is a custom font sized at Apple's default ("Large") point size for its text
/// style and scaled with `relativeTo:`, so Dynamic Type still scales every role.
enum Typography {
  static let display = Font.custom(FontFamily.lora, size: 34, relativeTo: .largeTitle)
  static let title = Font.custom(FontFamily.lora, size: 22, relativeTo: .title2).weight(.medium)
  /// The month's collected total on Cobros. A single figure with no column to line up with, so it
  /// keeps Lora's proportional numerals.
  static let hero = Font.custom(FontFamily.lora, size: 34, relativeTo: .largeTitle)
  static let headline = Font.custom(FontFamily.alloSemiBold, size: 17, relativeTo: .headline)
  static let body = Font.custom(FontFamily.alloRegular, size: 17, relativeTo: .body)
  static let subheadline = Font.custom(FontFamily.alloRegular, size: 15, relativeTo: .subheadline)
  static let footnote = Font.custom(FontFamily.alloRegular, size: 13, relativeTo: .footnote)
  static let eyebrow = Font.custom(FontFamily.alloMedium, size: 13, relativeTo: .footnote)
  static let badge = Font.custom(FontFamily.alloMedium, size: 15, relativeTo: .subheadline)
  /// Amounts always use monospaced digits (Allo's `tnum` tabular figures).
  static let amount = Font.custom(FontFamily.alloSemiBold, size: 17, relativeTo: .headline).monospacedDigit()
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
    bar.titleTextAttributes = [.font: lora(17, weight: .semibold, style: .headline), .foregroundColor: ink]

    let segmented = UISegmentedControl.appearance()
    segmented.setTitleTextAttributes([.font: allo(FontFamily.alloMedium, 13, style: .footnote)], for: .normal)
    segmented.setTitleTextAttributes([.font: allo(FontFamily.alloSemiBold, 13, style: .footnote)], for: .selected)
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
