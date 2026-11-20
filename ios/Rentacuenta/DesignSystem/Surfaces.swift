import SwiftUI

/// The app has one surface, the canvas (white, or near-black in dark mode). Every screen sits on
/// it: the tabs, the sheets, the question flows, welcome and loading. Rows are separated by thin
/// dividers; the only filled shapes are a question's field and the quiet circles and bars.
extension View {
  /// The canvas behind a screen that is not a list (welcome, loading).
  func canvasBackground() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.canvas)
  }

  /// A plain list on the canvas, rows separated by thin dividers, no grouped cards. Margins and
  /// insets stay the system's.
  func canvasList() -> some View {
    listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background(Palette.canvas)
  }

  /// A question step's form on the canvas. It keeps the system's inset grouped layout so the one
  /// field sits in a rounded row (`fieldRows()`), like a filled text field.
  func canvasForm() -> some View {
    scrollContentBackground(.hidden)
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

  /// The field of a question step: the quiet fill on the canvas.
  func fieldRows() -> some View {
    listRowBackground(Palette.fill)
  }

  /// The one primary action of a sheet or question step, pinned to the bottom and lifted with the
  /// keyboard. Tabs keep their action inline, above the tab bar.
  func bottomAction(@ViewBuilder _ action: () -> some View) -> some View {
    safeAreaBar(edge: .bottom) {
      action().scenePadding()
    }
  }
}

/// The loading state of every screen: "Cargando…" in secondary ink, centered on the canvas.
struct LoadingState: View {
  var body: some View {
    ProgressView("Cargando…")
      .foregroundStyle(Palette.inkSecondary)
      .canvasBackground()
  }
}
