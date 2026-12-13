import RentacuentaCore
import SwiftUI

/// The welcome screen's backdrop: a tilted field of the app's own data (names, amounts, rent
/// scores, "Pagado") in faint ink, fading out toward the middle of the screen. It fades in on
/// appear and its rows drift very slowly, alternating direction, like a ledger seen in passing.
/// Purely decorative, so it is hidden from VoiceOver, ignores taps and keeps one size at every
/// Dynamic Type setting. With Reduce Motion on it is still; with Increase Contrast it is left out.
struct WelcomeBackdrop: View {
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isVisible = false

  @Environment(\.colorScheme) private var colorScheme

  /// Faint enough to read as texture rather than text. Light ink on near-black reads much weaker
  /// than dark ink on light gray at the same alpha, so dark mode needs about twice as much.
  private static let lightInkOpacity = 0.07
  private static let darkInkOpacity = 0.14
  private static let tilt = Angle.degrees(-14)
  /// Where the fade reaches transparent, as a fraction of the screen height.
  private static let fadeEnd = 0.55
  private static let fadeIn = Animation.easeOut(duration: 1.6)
  /// Points per second. Slow enough that the motion is felt more than watched.
  private static let baseSpeed = 6.0
  private static let speedStep = 1.5

  private static let lines: [[BackdropItem]] = [
    [.name("Ana López"), .amount(1_250_000), .score("83.0"), .word("Pagado")],
    [.score("79.8"), .word("Depto 3"), .name("Luis Ortega"), .amount(980_000)],
    [.amount(720_000), .word("Excelente"), .name("Mariana Ruiz"), .score("88.4")],
    [.name("Jorge Méndez"), .word("CoDi®"), .amount(1_100_000), .word("Pagado")],
    [.word("5 dic"), .score("83.0"), .name("Sofía Herrera"), .amount(1_480_000)],
    [.amount(860_000), .name("Daniel Cruz"), .word("Bueno"), .score("76.2")],
    [.name("Ana López"), .word("Pagado"), .amount(1_250_000), .word("15 dic")],
    [.score("91.0"), .name("Carmen Flores"), .amount(650_000), .word("CoDi®")],
  ]

  /// Taller than the screen so the tilted edges never show inside the fade.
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
        .opacity(isVisible || reduceMotion ? 1 : 0)
        .onAppear {
          guard !reduceMotion else { return }
          withAnimation(Self.fadeIn) { isVisible = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  private var field: some View {
    VStack(spacing: Spacing.stackRegular) {
      ForEach(Self.rows.indices, id: \.self) { index in
        DriftingRow(
          items: Self.rows[index],
          speed: Self.baseSpeed + Self.speedStep * Double(index % 4),
          leftward: index.isMultiple(of: 2),
          isAnimated: !reduceMotion)
          // Staggered starts break the grid so it reads as a loose collage, not a table.
          .offset(x: Spacing.sectionGap * CGFloat(index % 3))
      }
    }
    .fixedSize()
    .foregroundStyle(Palette.ink.opacity(colorScheme == .dark ? Self.darkInkOpacity : Self.lightInkOpacity))
    .dynamicTypeSize(.large)
    .rotationEffect(Self.tilt)
    .offset(y: Self.lift)
  }
}

/// One backdrop row, repeated end to end and shifted by exactly one repeat per loop, so the drift
/// never jumps. Four repeats keep the tilted screen covered across the whole loop.
private struct DriftingRow: View {
  let items: [BackdropItem]
  let speed: Double
  let leftward: Bool
  let isAnimated: Bool
  @State private var repeatWidth: CGFloat = 0

  private static let repeats = 4

  var body: some View {
    let cycle = repeatWidth + Spacing.sectionGap
    let strip = HStack(alignment: .firstTextBaseline, spacing: Spacing.sectionGap) {
      ForEach(0..<Self.repeats, id: \.self) { copy in
        group
          .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if copy == 0 { repeatWidth = width }
          }
      }
    }
    if isAnimated && repeatWidth > 0 {
      strip.keyframeAnimator(initialValue: 0.0, repeating: true) { content, travelled in
        content.offset(x: leftward ? cycle / 2 - travelled : travelled - cycle / 2)
      } keyframes: { _ in
        LinearKeyframe(cycle, duration: cycle / speed)
      }
    } else {
      strip
    }
  }

  private var group: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.sectionGap) {
      ForEach(items.indices, id: \.self) { index in items[index].text }
    }
  }
}

private enum BackdropItem {
  case name(String), amount(Int), score(String), word(String)

  @ViewBuilder var text: some View {
    switch self {
    case .name(let name): Text(name).serifFont(Typography.display)
    case .amount(let centavos): Text(Money.format(centavos: centavos)).font(Typography.amount)
    case .score(let score): Text(score).serifFont(Typography.hero)
    case .word(let word): Text(word).font(Typography.eyebrow)
    }
  }
}
