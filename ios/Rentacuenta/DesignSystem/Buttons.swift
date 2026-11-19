import SwiftUI

/// Full-width filled button, `buttonHeight` tall (taller when the text needs it), `radius.md`.
struct PrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(Typography.headline)
      .multilineTextAlignment(.center)
      .foregroundStyle(isEnabled ? Color.white : Color.secondary)
      .buttonChrome(fill: isEnabled ? Color.brand : Color(.tertiarySystemFill), isPressed: configuration.isPressed)
  }
}

/// Full-width tinted-text button on a neutral fill. Destructive buttons use red text.
struct SecondaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    let tint: Color = configuration.role == .destructive ? .red : .brand
    configuration.label
      .font(Typography.headline)
      .multilineTextAlignment(.center)
      .foregroundStyle(isEnabled ? tint : Color.secondary)
      .buttonChrome(fill: Color(.tertiarySystemFill), isPressed: configuration.isPressed)
  }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
  static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
  static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

extension View {
  fileprivate func buttonChrome(fill: Color, isPressed: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
    return
      self
      .padding(.horizontal, Spacing.space4)
      .padding(.vertical, Spacing.space3)
      .frame(maxWidth: .infinity, minHeight: Size.buttonHeight)
      .background(fill, in: shape)
      .contentShape(shape)
      .opacity(isPressed ? 0.7 : 1)
  }
}

/// Primary action pinned to the bottom of a form, on a bar background.
struct PrimaryActionButton: View {
  let title: String
  var isLoading = false
  var isEnabled = true
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ZStack {
        Text(title).opacity(isLoading ? 0 : 1)
        if isLoading { ProgressView() }
      }
    }
    .buttonStyle(.primary)
    .disabled(!isEnabled || isLoading)
    .accessibilityIdentifier(identifier)
    .padding(.horizontal, Spacing.screenMargin)
    .padding(.vertical, Spacing.space2)
    .background(.bar)
  }
}
