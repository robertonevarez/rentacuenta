import RentacuentaCore
import SwiftUI

/// The welcome screen's hero: a small, real-looking slice of Cobros. When it appears, the pending
/// rent turns paid and the rent score counts up from 79.8 to 83.0, which is the app's whole pitch
/// in one motion. With Reduce Motion on it shows the end state without animating.
struct WelcomeHero: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isPaid = false
  @State private var score = WelcomeHero.startScore

  private static let startScore = 79.8
  private static let endScore = 83.0

  var body: some View {
    VStack(spacing: Spacing.sectionGap) {
      VStack(spacing: Spacing.space3) {
        RentRow(
          name: "Ana López", unit: "Depto 3", detail: "Vence el 5 de dic",
          amount: Money.format(centavos: 1_250_000), badge: "Pagado", tone: .success)
        Divider().overlay(Palette.separator)
        RentRow(
          name: "Luis Ortega", unit: "Depto 5", detail: "Vence el 15 de dic",
          amount: Money.format(centavos: 980_000), badge: isPaid ? "Pagado" : "Pendiente",
          tone: isPaid ? .success : .warning)
      }
      .padding(Spacing.space4)
      .background(Palette.rowBackground, in: .rect(cornerRadius: Spacing.cardRadius))

      VStack(spacing: Spacing.stackTight) {
        Text("Puntaje de renta")
          .font(Typography.eyebrow)
          .foregroundStyle(Palette.inkSecondary)
        Text(score, format: .number.precision(.fractionLength(1)))
          .font(Typography.hero)
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText(value: score))
        Text(isPaid ? "Excelente" : "Bueno")
          .font(Typography.subheadline)
          .foregroundStyle(Palette.inkSecondary)
          .contentTransition(.opacity)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Ejemplo: llega el pago de Luis Ortega por CoDi y el puntaje de renta sube de 79.8, bueno, a 83.0, excelente.")
    .accessibilityIdentifier("welcome.hero")
    .task { await play() }
  }

  private func play() async {
    guard !isPaid else { return }
    if reduceMotion {
      isPaid = true
      score = Self.endScore
      return
    }
    try? await Task.sleep(for: .milliseconds(900))
    withAnimation(.smooth(duration: 0.4)) { isPaid = true }
    try? await Task.sleep(for: .milliseconds(250))
    withAnimation(.smooth(duration: 1.2)) { score = Self.endScore }
  }
}
