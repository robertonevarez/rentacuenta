import SwiftUI

/// Button styling shared by every screen. The system styles keep their shape, height, glass and
/// roles; we only set the label face, Allo Medium (docs/design-system.md, Type). SwiftUI has no
/// environment value that targets button labels alone, so each button opts in through one of these.
extension View {
  /// The single prominent action of a screen, outside a list: full width, large, ink glass.
  func primaryActionStyle() -> some View {
    buttonStyle(.glassProminent)
      .controlSize(.large)
      .buttonSizing(.flexible)
      .font(Typography.button)
  }

  /// A secondary action next to the primary one: same size, clear glass.
  func secondaryActionStyle() -> some View {
    buttonStyle(.glass)
      .controlSize(.large)
      .buttonSizing(.flexible)
      .font(Typography.button)
  }

  /// Allo Medium for buttons that keep their system style: list rows, toolbar items, destructive
  /// rows and text buttons.
  func buttonFont() -> some View {
    font(Typography.button)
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
        .buttonFont()
        .disabled(isDisabled)
        .accessibilityIdentifier(identifier)
    }
  }
}
