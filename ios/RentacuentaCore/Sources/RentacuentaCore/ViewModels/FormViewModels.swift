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

  private let session: SessionContext

  public init(session: SessionContext) { self.session = session }

  public var isLabelValid: Bool {
    let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
    return !l.isEmpty && l.utf16.count <= 80
  }

  public var canSave: Bool { isLabelValid && !isSaving }

  public func save() async -> String? {
    guard canSave else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
      return try await session.api.createUnit(
        token: session.token, label: label.trimmingCharacters(in: .whitespacesAndNewlines),
        address: trimmedAddress.isEmpty ? nil : trimmedAddress)
    } catch {
      errorMessage = session.onError(error)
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

  public var isNameValid: Bool {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return !n.isEmpty && n.utf16.count <= 120
  }

  public var canSave: Bool { isNameValid && Phone.isValid(phone) && !isOwnPhone && !isSaving }

  public func save() async -> String? {
    guard canSave else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      return try await session.api.createTenant(
        token: session.token, name: name.trimmingCharacters(in: .whitespacesAndNewlines), phone: Phone.normalize(phone))
    } catch {
      errorMessage = session.onError(error)
      return nil
    }
  }
}

@MainActor
@Observable
public final class AddClabeViewModel {
  public var alias = "Cuenta de rentas"
  public var holderName = ""
  public var clabe = "" {
    didSet { if clabe != Digits.sanitize(clabe, max: CLABE.length) { clabe = Digits.sanitize(clabe, max: CLABE.length) } }
  }
  public var entity: BankEntity = .person
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?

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

  public var isHolderValid: Bool { !holderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  public var isAliasValid: Bool { !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  public var canSave: Bool { isAliasValid && isHolderValid && CLABE.isValid(clabe) && !isSaving }

  public func save() async -> String? {
    guard canSave else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      return try await session.api.registerBankAccount(
        token: session.token,
        account: NewBankAccount(
          alias: alias.trimmingCharacters(in: .whitespacesAndNewlines),
          holderName: holderName.trimmingCharacters(in: .whitespacesAndNewlines), clabe: clabe, entity: entity))
    } catch {
      errorMessage = session.onError(error)
      return nil
    }
  }
}
