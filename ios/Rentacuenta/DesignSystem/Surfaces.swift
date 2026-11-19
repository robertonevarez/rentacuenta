import SwiftUI

extension View {
  /// Ivory (or warm near-black) behind a `List` or `Form`, in place of the system grouped gray.
  /// Insets, corner radii and the glass bars stay the system's.
  func warmGroupedBackground() -> some View {
    scrollContentBackground(.hidden)
      .background(Palette.background)
  }

  /// Ivory behind a screen that is not a list (welcome, empty states, loading).
  func warmBackground() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.background)
  }

  /// Row background for the rows of the sections it wraps.
  func warmRows() -> some View {
    listRowBackground(Palette.rowBackground)
  }
}
