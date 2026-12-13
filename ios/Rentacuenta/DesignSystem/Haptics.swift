import RentacuentaCore
import SwiftUI

/// The app's haptics: four meanings, each one system feedback (docs/design-system.md, "Haptics").
/// They are rare on purpose: none for navigation, opening sheets, typing, scrolling, refreshing,
/// moving between steps or destructive actions, and never on top of a system control's own tick.
/// Screens play them with `.haptic(...)`; `.sensoryFeedback` lives only in this file, which the
/// design check enforces.
enum Haptic {
  /// Money landing and real milestones: a charge turns paid, the score rises, an invite to collect
  /// rent is accepted, a CLABE turns "Activa".
  case money
  /// Choosing one option among several: text tabs, an option list in a question step.
  case selection
  /// Something you created or sent went through: a final "Guardar" or "Crear", a CoDi® request
  /// sent, a link made or copied, Avisos turned on.
  case confirm
  /// A submit failed: a wrong SMS code, a rejected CLABE, a server error under the button.
  case failure

  var feedback: SensoryFeedback {
    switch self {
    case .money: .success
    case .selection: .selection
    // The light preset at full intensity: one short tap, clearly apart from the two-beat success and
    // still felt during a sheet's dismissal. A soft impact at 0.6 was too easy to miss in the hand.
    case .confirm: .impact(weight: .light)
    case .failure: .error
    }
  }
}

extension View {
  /// Plays `haptic` whenever `trigger` changes.
  func haptic<T: Equatable>(_ haptic: Haptic, trigger: T) -> some View {
    sensoryFeedback(haptic.feedback, trigger: trigger)
  }

  /// Plays the haptic `decide` returns for a change of `trigger`, or none for nil.
  func haptic<T: Equatable>(trigger: T, _ decide: @escaping (_ old: T, _ new: T) -> Haptic?) -> some View {
    sensoryFeedback(trigger: trigger) { old, new in decide(old, new)?.feedback }
  }

  /// Plays `haptic` each time `count` grows while `isOn`; a change that arrives while it is off
  /// (the screen covered or on another tab) stays silent and never plays later.
  func haptic(_ haptic: Haptic, whenGrows count: Int, isOn: Bool) -> some View {
    self.haptic(trigger: count) { old, new in new > old && isOn ? haptic : nil }
  }

  /// One confirm per successful submit and one failure per failed one. `confirms: false` keeps only
  /// the failure, for submits whose success is felt another way (signing in, accepting an invite).
  func submitHaptics(_ outcomes: SubmitOutcomes, confirms: Bool = true) -> some View {
    haptic(trigger: outcomes) { old, new in submitHaptic(old, new, confirms: confirms) }
  }

  /// `submitHaptics` for each step of a flow pushed without its own sheet (sign-in): only the step
  /// on screen plays, so the steps behind it in the navigation stack never add a second one.
  func submitHapticsWhileVisible(_ outcomes: SubmitOutcomes, confirms: Bool = true) -> some View {
    modifier(VisibleSubmitHaptics(outcomes: outcomes, confirms: confirms))
  }
}

private func submitHaptic(_ old: SubmitOutcomes, _ new: SubmitOutcomes, confirms: Bool) -> Haptic? {
  if new.failures > old.failures { return .failure }
  return confirms && new.successes > old.successes ? .confirm : nil
}

private struct VisibleSubmitHaptics: ViewModifier {
  let outcomes: SubmitOutcomes
  let confirms: Bool
  @State private var isVisible = false

  func body(content: Content) -> some View {
    content
      .onAppear { isVisible = true }
      .onDisappear { isVisible = false }
      .haptic(trigger: outcomes) { old, new in
        isVisible ? submitHaptic(old, new, confirms: confirms) : nil
      }
  }
}

extension Binding where Value: Equatable {
  /// The same binding, calling `picked` when a person sets a different value through it, so a
  /// selection haptic follows a tap and never a value the app sets itself (an autoselect after
  /// live data). Count the picks in the screen's state and play `.haptic(.selection, trigger:)` on
  /// the step, not on the picker: an inline picker becomes one list row per option.
  func onPick(_ picked: @escaping () -> Void) -> Binding<Value> {
    Binding(
      get: { wrappedValue },
      set: { newValue in
        guard newValue != wrappedValue else { return }
        wrappedValue = newValue
        picked()
      })
  }
}
