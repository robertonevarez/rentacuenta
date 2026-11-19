import SwiftUI

/// A validation or server error, in red with a symbol so it does not rely on color alone.
/// Usually placed in a `Form` section footer.
struct ErrorText: View {
  let message: String?
  var identifier = "form.error"

  var body: some View {
    if let message {
      Label(message, systemImage: "exclamationmark.circle.fill")
        .font(Typography.footnote)
        .foregroundStyle(.red)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(identifier)
    }
  }
}
