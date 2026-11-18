import RentacuentaCore
import SwiftUI

extension BadgeTone {
  /// Each fill keeps white text above 4.5:1 contrast.
  var fill: Color {
    switch self {
    case .success: return Color(red: 0x1C / 255, green: 0x73 / 255, blue: 0x33 / 255)
    case .warning: return Color(red: 0x9A / 255, green: 0x5B / 255, blue: 0x00 / 255)
    case .danger: return Color(red: 0xB3 / 255, green: 0x26 / 255, blue: 0x1E / 255)
    case .neutral: return Color(red: 0x55 / 255, green: 0x55 / 255, blue: 0x5F / 255)
    }
  }
}

struct StatusBadge: View {
  let text: String
  let tone: BadgeTone

  var body: some View {
    Text(text)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.white)
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
      .background(tone.fill, in: Capsule())
      .fixedSize()
  }
}

/// Large, full-width primary action pinned to the bottom of a form.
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
        if isLoading { ProgressView().tint(.white) }
      }
      .font(.headline)
      .frame(maxWidth: .infinity, minHeight: 32)
    }
    .buttonStyle(.borderedProminent)
    .controlSize(.large)
    .disabled(!isEnabled || isLoading)
    .accessibilityIdentifier(identifier)
    .padding(.horizontal)
    .padding(.vertical, 8)
    .background(.bar)
  }
}

struct ErrorText: View {
  let message: String?
  var identifier = "form.error"

  var body: some View {
    if let message {
      Label(message, systemImage: "exclamationmark.circle.fill")
        .font(.subheadline)
        .foregroundStyle(.red)
        .accessibilityIdentifier(identifier)
    }
  }
}
