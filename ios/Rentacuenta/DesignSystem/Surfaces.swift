import SwiftUI

/// The app has one surface, the canvas (white, or near-black in dark mode, with a faint blue glow
/// at the bottom: `CanvasBackground`). Every screen sits on it: the tabs, the sheets, the question
/// flows, welcome and loading. Rows are clear so the glow shows through, separated by thin dividers;
/// the only filled shapes are a question's field and the quiet circles and bars.
extension View {
  /// The canvas behind a screen that is not a list (welcome, loading, the payment layout), or
  /// behind a screen's whole content.
  func canvasBackground() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { CanvasBackground() }
  }

  /// A plain list on the canvas, rows separated by thin dividers, no grouped cards. Margins and
  /// insets stay the system's. A section with a label or a footer is a `CanvasSection`, never a
  /// `Section` header or footer: a plain list pins those while it scrolls, on an opaque band that
  /// cuts through the glow.
  func canvasList() -> some View {
    listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background { CanvasBackground() }
  }

  /// A question step's form on the canvas. It keeps the system's inset grouped layout so the one
  /// field sits in a rounded row (`fieldRows()`), like a filled text field.
  func canvasForm() -> some View {
    scrollContentBackground(.hidden)
      .background { CanvasBackground() }
  }

  /// Rows on the canvas, with palette dividers. Clear, so the canvas glow shows behind them.
  func canvasRows() -> some View {
    listRowBackground(Color.clear)
      .listRowSeparatorTint(Palette.separator)
  }

  /// A block on the canvas that is not a row (a header, the Cobros total, an action): no divider.
  func canvasBlock() -> some View {
    listRowBackground(Color.clear)
      .listRowSeparator(.hidden)
  }

  /// A canvas block that sets its own gap to the next row up or down: on each edge given, the
  /// system's row inset is replaced by exactly that gap, so two blocks in a row (or in adjacent
  /// sections) sit a token apart. Edges left nil keep the system inset; the side margins are always
  /// the system's.
  func canvasBlock(top: CGFloat? = nil, bottom: CGFloat? = nil) -> some View {
    rowGaps(top: top, bottom: bottom).canvasBlock()
  }

  /// A section label or footer row of a `CanvasSection`. Only its bottom divider is hidden: that
  /// keeps the label off the first row and the footer drawing none, while the divider above a
  /// footer (under the section's last row) stays.
  fileprivate func canvasSectionEdge(top: CGFloat, bottom: CGFloat) -> some View {
    rowGaps(top: top, bottom: bottom)
      .listRowBackground(Color.clear)
      .listRowSeparatorTint(Palette.separator)
      .listRowSeparator(.hidden, edges: .bottom)
  }

  private func rowGaps(top: CGFloat?, bottom: CGFloat?) -> some View {
    var edges: Edge.Set = []
    if top != nil { edges.insert(.top) }
    if bottom != nil { edges.insert(.bottom) }
    return padding(.top, top ?? 0)
      .padding(.bottom, bottom ?? 0)
      .listRowInsets(edges, 0)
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

  /// The one primary action of a tab whose page scrolls (Puntaje), pinned above the tab bar. The bar
  /// joins the list's safe area, so the last row scrolls clear of the button, and the fixed vertical
  /// gaps keep the button off the tab bar whatever the scene padding is.
  func tabBottomAction(@ViewBuilder _ action: () -> some View) -> some View {
    safeAreaBar(edge: .bottom) {
      action()
        .scenePadding(.horizontal)
        .padding(.top, Spacing.stackRegular)
        .padding(.bottom, Spacing.inlineGap)
    }
  }
}

/// The canvas with its glow: a faint blue rising from the bottom edge and fading out a little
/// under halfway up, so the white (or near-black) surface isn't flat. It reaches the physical edges,
/// behind the bars and the keyboard, and sits behind everything, never over content.
struct CanvasBackground: View {
  private static let stops: [Gradient.Stop] = {
    let falloff = Palette.canvasGlowFalloff
    return falloff.indices.map { index in
      Gradient.Stop(
        color: Palette.canvasGlow.opacity(falloff[index]),
        location: Spacing.canvasGlowHeight * CGFloat(index) / CGFloat(falloff.count - 1))
    }
  }()

  var body: some View {
    LinearGradient(stops: Self.stops, startPoint: .bottom, endPoint: .top)
      .background(Palette.canvas)
      .ignoresSafeArea()
  }
}

/// A section of a canvas list, with its label and footer as clear rows instead of a `Section`
/// header and footer. A plain list pins a header to the top and a footer to the bottom while the
/// section scrolls under them and paints each on an opaque band of the canvas color, which leaves
/// a hard edge across the glow; there is no API to clear that band. As rows they scroll with the
/// content and the glow shows through. A nil label, or a footer that draws nothing (an `ErrorText`
/// without a message, an `if` that fails), adds no row.
struct CanvasSection<Content: View, Footer: View>: View {
  let label: String?
  let content: Content
  let footer: Footer

  init(_ label: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
    self.label = label
    self.content = content()
    self.footer = footer()
  }

  var body: some View {
    Section {
      if let label {
        SectionLabel(label)
          .canvasSectionEdge(top: Spacing.sectionLabelLead, bottom: Spacing.sectionLabelGap)
      }
      content
      footer
        .canvasSectionEdge(top: Spacing.sectionFooterGap, bottom: Spacing.sectionFooterTrail)
    }
  }
}

extension CanvasSection where Footer == EmptyView {
  init(_ label: String? = nil, @ViewBuilder content: () -> Content) {
    self.init(label, content: content, footer: { EmptyView() })
  }
}

/// The break a section label makes, without the label: a clear row that keeps the divider under the
/// row above it and draws none of its own. For a section of one row that names itself, after
/// labeled ones (the rental detail's "Terminar renta"). Its height is the list's minimum row height, about a label
/// row's.
struct CanvasSectionBreak: View {
  var body: some View {
    Color.clear
      .accessibilityHidden(true)
      .canvasSectionEdge(top: Spacing.sectionLabelLead, bottom: Spacing.sectionLabelGap)
  }
}

/// A first load that failed: the error and "Reintentar", which restarts the screen's subscriptions.
/// Screens show it instead of `LoadingState` once an error arrives before their data, so a failed
/// query never leaves them loading for good.
struct LoadFailedState: View {
  let message: String
  var identifier = "load.retry"
  let retry: () -> Void

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: Spacing.stackRegular) {
          ErrorText(message: message)
          Button("Reintentar", action: retry)
            .buttonFont()
            .accessibilityIdentifier(identifier)
        }
        .canvasBlock()
      }
    }
    .canvasList()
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
