import Foundation
import Observation

/// Credentials a signed-in screen needs. `onError` routes NO_AUTORIZADO back to login.
public struct SessionContext: Sendable {
  public let api: any RentacuentaAPI
  public let token: String
  public let onError: @MainActor @Sendable (Error) -> String

  public init(api: any RentacuentaAPI, token: String, onError: @escaping @MainActor @Sendable (Error) -> String) {
    self.api = api
    self.token = token
    self.onError = onError
  }
}

@MainActor
@Observable
public final class AddUnitViewModel {
  public var label = ""
  public var address = ""
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()

  private let session: SessionContext

  public init(session: SessionContext) { self.session = session }

  public var isLabelValid: Bool { TextLimit.length(label) > 0 && TextLimit.fits(label, TextLimit.unitLabel) }
  public var labelHint: String? { TextLimit.hint(label, TextLimit.unitLabel) }
  public var isAddressValid: Bool { TextLimit.fits(address, TextLimit.address) }
  public var addressHint: String? { TextLimit.hint(address, TextLimit.address) }

  public var canSave: Bool { isLabelValid && isAddressValid && !isSaving }

  public func save() async -> String? {
    guard canSave else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
      let id = try await session.api.createUnit(
        token: session.token, label: label.trimmingCharacters(in: .whitespacesAndNewlines),
        address: trimmedAddress.isEmpty ? nil : trimmedAddress)
      outcomes.succeed()
      return id
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      return nil
    }
  }
}

@MainActor
@Observable
public final class AddTenantViewModel {
  public var name = ""
  public var phone = "" {
    didSet { if phone != Phone.input(phone) { phone = Phone.input(phone) } }
  }
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()

  private let session: SessionContext
  private let ownPhone: String?

  public init(session: SessionContext, ownPhone: String? = nil) {
    self.session = session
    self.ownPhone = ownPhone
  }

  public var isOwnPhone: Bool { Phone.isValid(phone) && Phone.normalize(phone) == ownPhone }

  public var phoneHint: String? {
    if isOwnPhone { return Messages.ownPhone }
    return Messages.phoneHint(for: phone)
  }

  public var isNameValid: Bool { TextLimit.length(name) > 0 && TextLimit.fits(name, TextLimit.personName) }
  public var nameHint: String? { TextLimit.hint(name, TextLimit.personName) }

  public var canSave: Bool { isNameValid && Phone.isValid(phone) && !isOwnPhone && !isSaving }

  public func save() async -> String? {
    guard canSave else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      let id = try await session.api.createTenant(
        token: session.token, name: name.trimmingCharacters(in: .whitespacesAndNewlines), phone: Phone.normalize(phone))
      outcomes.succeed()
      return id
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      return nil
    }
  }
}

@MainActor
@Observable
public final class AddClabeViewModel {
  /// The questions in order; "Guardar" is on the last one.
  public enum Step: Hashable, CaseIterable, Sendable { case clabe, holder, entity, alias }

  public var alias = "Cuenta de rentas"
  public var holderName = ""
  public var clabe = "" {
    didSet {
      if clabe != Digits.sanitize(clabe, max: CLABE.length) { clabe = Digits.sanitize(clabe, max: CLABE.length) }
      if clabe != oldValue, errorStep == .clabe {
        errorMessage = nil
        errorStep = nil
      }
    }
  }
  public var entity: BankEntity = .person
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()
  /// The step where the answer behind `errorMessage` is typed; nil when no single answer caused it.
  public private(set) var errorStep: Step?

  private let session: SessionContext

  public init(session: SessionContext, holderName: String = "") {
    self.session = session
    self.holderName = holderName
  }

  /// Shown under the field once it has something in it.
  public var clabeHint: String? {
    guard !clabe.isEmpty, let problem = CLABE.problem(clabe) else { return nil }
    return CLABE.message(for: problem)
  }

  public var isTestClabe: Bool { clabe == CLABE.peyTestClabe }

  public var isHolderValid: Bool {
    TextLimit.length(holderName) > 0 && TextLimit.fits(holderName, TextLimit.holderName)
  }
  public var holderHint: String? { TextLimit.hint(holderName, TextLimit.holderName) }
  public var isAliasValid: Bool { TextLimit.length(alias) > 0 && TextLimit.fits(alias, TextLimit.accountAlias) }
  public var aliasHint: String? { TextLimit.hint(alias, TextLimit.accountAlias) }

  public var canSave: Bool { isAliasValid && isHolderValid && CLABE.isValid(clabe) && !isSaving }

  /// The error on the step where its answer is typed, and on the last step with where to go back to.
  public func footerError(for step: Step) -> String? {
    guard let errorMessage else { return nil }
    if errorStep == step { return errorMessage }
    guard step == .alias else { return nil }
    return errorStep == .clabe ? "\(errorMessage) Regresa a la CLABE." : errorMessage
  }

  public func save() async -> String? {
    guard canSave else { return nil }
    isSaving = true
    errorMessage = nil
    errorStep = nil
    defer { isSaving = false }
    do {
      let id = try await session.api.registerBankAccount(
        token: session.token,
        account: NewBankAccount(
          alias: alias.trimmingCharacters(in: .whitespacesAndNewlines),
          holderName: holderName.trimmingCharacters(in: .whitespacesAndNewlines), clabe: clabe, entity: entity))
      outcomes.succeed()
      return id
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      switch (error as? APIError)?.code {
      case "CLABE_REPETIDA", "CLABE_INVALIDA": errorStep = .clabe
      default: errorStep = nil
      }
      return nil
    }
  }
}
