import SwiftUI

extension View {
  /// The palette background (neutral light gray, or near-black) behind a `List` or `Form`, in place
  /// of the system grouped gray.
  /// Insets, corner radii and the glass bars stay the system's.
  func paletteGroupedBackground() -> some View {
    scrollContentBackground(.hidden)
      .background(Palette.background)
  }

  /// The palette background behind a screen that is not a list (welcome, empty states, loading).
  func paletteBackground() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.background)
  }

  /// Row background for the rows of the sections it wraps.
  func paletteRows() -> some View {
    listRowBackground(Palette.rowBackground)
  }
}
