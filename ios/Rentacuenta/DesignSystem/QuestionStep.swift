import SwiftUI

extension EnvironmentValues {
  /// Closes the sheet that hosts a question flow. Pushed steps can't use `dismiss`, which would pop
  /// the step instead of closing the sheet.
  @Entry var closeSheet: (() -> Void)?
}

/// One screen, one input (docs/design-system.md, "One input per screen"): a centered question, the
/// field, help or errors in the footer, and the screen's single action in a bar that rises with the
/// keyboard. Text fields get focus when the step appears.
struct QuestionStep<Field: View, Footer: View>: View {
  let title: String
  var message: String?
  let actionTitle: String
  var isLoading = false
  let canContinue: Bool
  let identifier: String
  let action: () -> Void
  @ViewBuilder let field: (FocusState<Bool>.Binding) -> Field
  @ViewBuilder let footer: () -> Footer
  @Environment(\.closeSheet) private var closeSheet
  @FocusState private var isFocused: Bool

  var body: some View {
    Form {
      Section {
        ScreenHeader(title: title, message: message)
      }
      .listRowBackground(Color.clear)
      Section {
        field($isFocused)
      } footer: {
        footer()
      }
      .paletteRows()
    }
    .paletteGroupedBackground()
    .scrollDismissesKeyboard(.interactively)
    // The centered header names the screen; the title stays for VoiceOver and the back menu.
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(removing: .title)
    .toolbar {
      if let closeSheet {
        ToolbarItem(placement: .topBarTrailing) {
          Button(role: .close, action: closeSheet)
            .buttonFont()
            .accessibilityLabel("Cancelar")
            .accessibilityIdentifier("form.cancel")
        }
      }
    }
    .onSubmit(submit)
    .safeAreaBar(edge: .bottom) {
      Button(action: submit) {
        // The spinner sits in an overlay so the label alone sizes the button: the large button's
        // control size would otherwise give the spinner a taller frame than the text and the
        // button would grow while loading.
        Text(actionTitle)
          .opacity(isLoading ? 0 : 1)
          .overlay {
            if isLoading {
              ProgressView().controlSize(.regular).tint(Palette.onInk)
            }
          }
          .foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .disabled(!canContinue || isLoading)
      .accessibilityIdentifier(identifier)
      .scenePadding()
    }
    .onAppear { isFocused = true }
  }

  private func submit() {
    if canContinue && !isLoading { action() }
  }
}

extension QuestionStep where Footer == EmptyView {
  init(
    title: String, message: String? = nil, actionTitle: String, isLoading: Bool = false, canContinue: Bool,
    identifier: String, action: @escaping () -> Void,
    @ViewBuilder field: @escaping (FocusState<Bool>.Binding) -> Field
  ) {
    self.init(
      title: title, message: message, actionTitle: actionTitle, isLoading: isLoading, canContinue: canContinue,
      identifier: identifier, action: action, field: field, footer: { EmptyView() })
  }
}

/// Pushes a flow's steps one screen at a time, so every screen keeps a single input and the system
/// back button and swipe return to the previous question. `next` pushes the following step.
struct QuestionFlow<Step: Hashable, Content: View>: View {
  let steps: [Step]
  var index = 0
  @ViewBuilder let content: (_ step: Step, _ next: @escaping () -> Void) -> Content
  @State private var showsNext = false

  var body: some View {
    content(steps[index]) { showsNext = true }
      .navigationDestination(isPresented: $showsNext) {
        if index + 1 < steps.count {
          QuestionFlow(steps: steps, index: index + 1, content: content)
        }
      }
  }
}

/// A sheet that runs a question flow in its own navigation stack, with the close button on every step.
struct QuestionSheet<Content: View>: View {
  var isBusy = false
  @ViewBuilder let content: () -> Content
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      content()
    }
    .environment(\.closeSheet, { dismiss() })
    .tint(Palette.ink)
    .interactiveDismissDisabled(isBusy)
  }
}
