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

  /// The flat canvas of the main tabs: a plain list on one background, rows separated by thin
  /// dividers, no grouped cards. Margins and insets stay the system's.
  func canvasList() -> some View {
    listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background(Palette.canvas)
  }

  /// Rows on the canvas, with palette dividers.
  func canvasRows() -> some View {
    listRowBackground(Palette.canvas)
      .listRowSeparatorTint(Palette.separator)
  }

  /// A block on the canvas that is not a row (a header, the Cobros total, an action): no divider.
  func canvasBlock() -> some View {
    listRowBackground(Palette.canvas)
      .listRowSeparator(.hidden)
  }

  /// Row background for the rows of the sections it wraps.
  func paletteRows() -> some View {
    listRowBackground(Palette.rowBackground)
  }
}
