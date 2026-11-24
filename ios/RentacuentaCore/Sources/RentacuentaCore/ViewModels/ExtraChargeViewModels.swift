import Foundation
import Observation

/// "Nuevo cobro" ("Otros cobros"): a one-off charge on a rental, such as the deposit or a water bill.
/// One question per screen: what it is for, its name when it is "Otro", how much and when it is due.
@MainActor
@Observable
public final class NewExtraChargeViewModel {
  public enum Step: Hashable, Sendable { case category, label, amount, dueDate }

  /// The longest name an "Otro" charge can have, as the backend checks it (`MAX_EXTRA_LABEL_LENGTH`).
  nonisolated public static let maxLabel = 24
  nonisolated public static let maxAmountCentavos = 100_000_000
  /// How far back or ahead of today the due date may be, as the backend checks it.
  static let maxDaysFromToday = 366

  public let leaseId: String
  /// The rental's last day, when it is ending: nothing can be due after it.
  public let endDate: String?
  /// The backend's date, as the rental screen had it.
  public let today: String

  public var category: ExtraCategory? { didSet { if category != oldValue { answerChanged() } } }
  public var label = "" { didSet { if label != oldValue { answerChanged() } } }
  public var amountText = "" { didSet { if amountText != oldValue { answerChanged() } } }
  public var dueDate: String { didSet { if dueDate != oldValue { answerChanged() } } }

  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  public private(set) var errorStep: Step?
  public private(set) var outcomes = SubmitOutcomes()

  private let session: SessionContext

  public init(session: SessionContext, leaseId: String, endDate: String? = nil, today: String) {
    self.session = session
    self.leaseId = leaseId
    self.endDate = endDate
    self.today = today
    self.dueDate = endDate.map { min($0, today) } ?? today
  }

  // MARK: Steps

  public let firstStep = Step.category

  public func step(after step: Step) -> Step? {
    switch step {
    case .category: return category == .other ? .label : .amount
    case .label: return .amount
    case .amount: return .dueDate
    case .dueDate: return nil
    }
  }

  public func isLast(_ step: Step) -> Bool { self.step(after: step) == nil }

  public func canContinue(_ step: Step) -> Bool {
    switch step {
    case .category: return category != nil
    case .label: return isLabelValid
    case .amount: return amountCentavos != nil
    case .dueDate: return canSave
    }
  }

  // MARK: Answers

  /// The name the backend stores for an extra: the category's, or the typed one with its spaces
  /// collapsed, 1 to 24 characters (UTF-16, as JavaScript counts). Nil when it can't be used.
  nonisolated public static func name(category: ExtraCategory, label: String?) -> String? {
    guard category == .other else { return category.label }
    let collapsed = (label ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !collapsed.isEmpty, collapsed.utf16.count <= maxLabel else { return nil }
    return collapsed
  }

  /// What the charge will be called: "Agua", or the typed name for "Otro".
  public var name: String? { category.flatMap { Self.name(category: $0, label: label) } }

  public var isLabelValid: Bool { Self.name(category: .other, label: label) != nil }
  public var labelHint: String? { TextLimit.hint(label, Self.maxLabel) }

  public var amountCentavos: Int? {
    guard let c = Money.parsePesos(amountText), c > 0, c <= Self.maxAmountCentavos else { return nil }
    return c
  }

  public var amountHint: String? { Messages.amountHint(amountText, max: Self.maxAmountCentavos) }

  public var earliestDueDate: String { MXDate.adding(days: -Self.maxDaysFromToday, to: today) }

  public var latestDueDate: String {
    let latest = MXDate.adding(days: Self.maxDaysFromToday, to: today)
    return endDate.map { min($0, latest) } ?? latest
  }

  public var isDueDateValid: Bool {
    MXDate.date(from: dueDate) != nil && dueDate >= earliestDueDate && dueDate <= latestDueDate
  }

  /// "Vence hoy.", "Vence el 5 dic." or "Venció el 5 dic.", under the date.
  public var dueDateText: String {
    let days = MXDate.days(from: dueDate, to: today)
    if days == 0 { return "Vence hoy." }
    return "\(days > 0 ? "Venció" : "Vence") el \(MXDate.short(dueDate))."
  }

  public var canSave: Bool { !isSaving && name != nil && amountCentavos != nil && isDueDateValid }

  // MARK: Saving

  /// The error on the step whose answer caused it, and on the last step whatever has no step.
  public func footerError(for step: Step) -> String? {
    guard let errorMessage else { return nil }
    if errorStep == step || (errorStep == nil && isLast(step)) { return errorMessage }
    return nil
  }

  private func answerChanged() {
    guard !isSaving else { return }
    errorMessage = nil
    errorStep = nil
  }

  /// Creates the charge. Returns its id.
  public func save() async -> String? {
    guard canSave, let category, let amount = amountCentavos else { return nil }
    isSaving = true
    errorMessage = nil
    errorStep = nil
    defer { isSaving = false }
    do {
      let id = try await session.api.createExtraCharge(
        token: session.token,
        charge: NewExtraCharge(
          leaseId: leaseId, category: category, label: category == .other ? name : nil, amountCentavos: amount,
          dueDate: dueDate))
      outcomes.succeed()
      return id
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      return nil
    }
  }
}
