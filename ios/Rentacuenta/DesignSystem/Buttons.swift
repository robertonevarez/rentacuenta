import SwiftUI

/// Button styling shared by every screen: Liquid Glass capsules with a quiet bevel inside the glass
/// (a light line along the top edge, a dark one along the bottom), and the label in Allo Medium
/// (docs/design-system.md, Type). The bevel is drawn inside `glassEffect`, so it moves with the glass
/// when it flexes under a touch. Each button opts in through one of these.
extension View {
  /// The single prominent action of a screen, outside a list: full width, glass tinted the primary
  /// system blue.
  func primaryActionStyle() -> some View {
    buttonStyle(BeveledGlassButtonStyle(prominent: true))
  }

  /// A secondary action next to the primary one: same size, clear glass.
  func secondaryActionStyle() -> some View {
    buttonStyle(BeveledGlassButtonStyle(prominent: false))
  }

  /// A filled alternative that doesn't compete with the primary: glass tinted ink (near black, near
  /// white in dark mode), for a second path such as the welcome screen's demo.
  func inkActionStyle() -> some View {
    buttonStyle(BeveledGlassButtonStyle(prominent: false, inked: true))
  }

  /// Allo Medium in the action blue for text buttons that keep their system style in lists, so they
  /// never read as plain text. Sets the foreground rather than the tint: a plain list draws button
  /// labels in the label color and ignores the tint.
  func buttonFont() -> some View {
    modifier(TextActionLabel())
  }

  /// Allo Medium in the danger red for a destructive text button (`role: .destructive`), set as the
  /// foreground for the same reason as `buttonFont()`.
  func destructiveButtonFont() -> some View {
    modifier(TextActionLabel(color: Palette.danger))
  }
}

private struct TextActionLabel: ViewModifier {
  var color = Palette.action
  @Environment(\.isEnabled) private var isEnabled

  func body(content: Content) -> some View {
    content
      .font(Typography.button)
      .foregroundStyle(color.opacity(isEnabled ? 1 : Palette.disabledOpacity))
  }
}

/// The large glass capsule behind `primaryActionStyle()` and `secondaryActionStyle()`. Built on
/// `glassEffect` rather than the system `.glassProminent`/`.glass` styles because those draw their
/// own shape, and a bevel laid over them would stay still while the glass flexes.
struct BeveledGlassButtonStyle: ButtonStyle {
  let prominent: Bool
  var inked = false

  func makeBody(configuration: Configuration) -> some View {
    BeveledGlassButton(prominent: prominent, inked: inked, label: configuration.label)
  }
}

private struct BeveledGlassButton<Label: View>: View {
  let prominent: Bool
  let inked: Bool
  let label: Label

  @Environment(\.isEnabled) private var isEnabled
  @ScaledMetric(relativeTo: .body) private var height = Spacing.buttonHeight

  var body: some View {
    label
      .font(Typography.button)
      .foregroundStyle(prominent ? Palette.onPrimary : inked ? Palette.onInk : Palette.ink)
      .multilineTextAlignment(.center)
      .padding(.horizontal, Spacing.buttonPadding)
      .padding(.vertical, Spacing.stackRegular)
      .frame(maxWidth: .infinity, minHeight: height)
      .overlay { Bevel(shape: Capsule()) }
      .contentShape(Capsule())
      .glassEffect(
        prominent
          ? .regular.tint(Palette.primary).interactive()
          : inked ? .regular.tint(Palette.ink).interactive() : .regular.interactive(),
        in: .capsule)
      .opacity(isEnabled ? 1 : Palette.disabledOpacity)
  }
}

/// The bevel of buttons and badges: a hairline inside the shape, light at the top and dark at the
/// bottom, fading out along the sides so it reads as light from above rather than an outline.
struct Bevel<S: InsettableShape>: View {
  let shape: S

  var body: some View {
    shape
      .strokeBorder(
        LinearGradient(
          stops: [
            .init(color: Palette.bevelHighlight, location: 0),
            .init(color: Palette.bevelHighlight.opacity(0), location: 0.4),
            .init(color: Palette.bevelShade.opacity(0), location: 0.6),
            .init(color: Palette.bevelShade, location: 1),
          ], startPoint: .top, endPoint: .bottom),
        lineWidth: Spacing.bevelWidth
      )
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}
/// The label of a primary button that can show progress while its action runs.
struct PrimaryButtonLabel: View {
  let title: String
  var isLoading = false

  var body: some View {
    // The spinner sits in an overlay so the label alone sizes the button: the large button's
    // control size would otherwise give the spinner a taller frame than the text and the
    // button would grow while loading.
    Text(title)
      .opacity(isLoading ? 0 : 1)
      .overlay {
        if isLoading {
          ProgressView().controlSize(.regular).tint(Palette.onPrimary)
        }
      }
      .foregroundStyle(Palette.onPrimary)
      .accessibilityLabel(title)
      .accessibilityValue(isLoading ? "Cargando" : "")
  }
}

/// The close button of every sheet and question flow, at the top trailing edge. The system draws
/// the glyph and its localized label ("Cerrar").
struct CloseButton: ToolbarContent {
  var identifier = "form.cancel"
  var isDisabled = false
  let action: () -> Void

  var body: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button(role: .close, action: action)
        .font(Typography.button)
        .disabled(isDisabled)
        .accessibilityIdentifier(identifier)
    }
  }
}
