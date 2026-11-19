import RentacuentaCore
import SwiftUI

/// The welcome screen's backdrop: a tilted field of the app's own data (names, amounts, rent
/// scores, "Pagado") in faint ink, fading out toward the middle of the screen. Purely decorative,
/// so it is hidden from VoiceOver, ignores taps and keeps one size at every Dynamic Type setting.
/// With Increase Contrast on it is left out.
struct WelcomeBackdrop: View {
  @Environment(\.colorSchemeContrast) private var contrast

  /// Faint enough to read as texture rather than text.
  private static let inkOpacity = 0.07
  private static let tilt = Angle.degrees(-14)
  /// Where the fade reaches transparent, as a fraction of the screen height.
  private static let fadeEnd = 0.55

  private static let lines: [[Item]] = [
    [.name("Ana López"), .amount(1_250_000), .score("83.0"), .word("Pagado")],
    [.score("79.8"), .word("Depto 3"), .name("Luis Ortega"), .amount(980_000)],
    [.amount(720_000), .word("Excelente"), .name("Mariana Ruiz"), .score("88.4")],
    [.name("Jorge Méndez"), .word("CoDi"), .amount(1_100_000), .word("Pagado")],
    [.word("5 dic"), .score("83.0"), .name("Sofía Herrera"), .amount(1_480_000)],
    [.amount(860_000), .name("Daniel Cruz"), .word("Bueno"), .score("76.2")],
    [.name("Ana López"), .word("Pagado"), .amount(1_250_000), .word("15 dic")],
    [.score("91.0"), .name("Carmen Flores"), .amount(650_000), .word("CoDi")],
  ]

  /// Taller and wider than the screen so the tilted edges never show inside the fade.
  private static let rows = lines + lines.reversed()
  private static let lift = -Spacing.sectionGap * 4

  var body: some View {
    if contrast != .increased {
      Color.clear
        .overlay(alignment: .top) { field }
        .clipped()
        .mask {
          LinearGradient(
            stops: [.init(color: .black, location: 0), .init(color: .clear, location: Self.fadeEnd)],
            startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  private var field: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      ForEach(Self.rows.indices, id: \.self) { index in
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sectionGap) {
          ForEach(Self.rows[index].indices, id: \.self) { column in
            Self.rows[index][column].text
          }
        }
        // Staggered starts break the grid so it reads as a loose collage, not a table.
        .offset(x: Spacing.sectionGap * CGFloat(index % 3))
      }
    }
    .fixedSize()
    .foregroundStyle(Palette.ink.opacity(Self.inkOpacity))
    .dynamicTypeSize(.large)
    .rotationEffect(Self.tilt)
    .offset(y: Self.lift)
  }

  private enum Item {
    case name(String), amount(Int), score(String), word(String)

    var text: some View {
      switch self {
      case .name(let name): Text(name).font(Typography.display)
      case .amount(let centavos): Text(Money.format(centavos: centavos)).font(Typography.amount)
      case .score(let score): Text(score).font(Typography.hero)
      case .word(let word): Text(word).font(Typography.eyebrow)
      }
    }
  }
}
