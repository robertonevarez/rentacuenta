import Foundation
import Observation

@MainActor
@Observable
public final class LoginViewModel {
  public var phone = "" {
    didSet { if phone != Digits.sanitize(phone, max: Phone.length) { phone = Digits.sanitize(phone, max: Phone.length) } }
  }
  public var pin = "" {
    didSet { if pin != Digits.sanitize(pin, max: PIN.length) { pin = Digits.sanitize(pin, max: PIN.length) } }
  }
  public private(set) var isSubmitting = false
  public private(set) var errorMessage: String?

  private let api: any RentacuentaAPI
  private let now: () -> Date

  public init(api: any RentacuentaAPI, now: @escaping () -> Date = { Date() }) {
    self.api = api
    self.now = now
  }

  public var canSubmit: Bool { Phone.isValid(phone) && PIN.isValid(pin) && !isSubmitting }

  public func submit() async -> AuthSuccess? {
    guard canSubmit else { return nil }
    isSubmitting = true
    errorMessage = nil
    defer { isSubmitting = false }
    do {
      let outcome = try await api.logIn(phone: phone, pin: pin)
      if case .success(let auth) = outcome { return auth }
      errorMessage = Messages.login(outcome, now: now())
      pin = ""
      return nil
    } catch {
      errorMessage = Messages.forError(error)
      return nil
    }
  }
}

@MainActor
@Observable
public final class SignUpViewModel {
  public var name = ""
  public var phone = "" {
    didSet { if phone != Digits.sanitize(phone, max: Phone.length) { phone = Digits.sanitize(phone, max: Phone.length) } }
  }
  public var pin = "" {
    didSet { if pin != Digits.sanitize(pin, max: PIN.length) { pin = Digits.sanitize(pin, max: PIN.length) } }
  }
  public var pinConfirmation = "" {
    didSet {
      if pinConfirmation != Digits.sanitize(pinConfirmation, max: PIN.length) {
        pinConfirmation = Digits.sanitize(pinConfirmation, max: PIN.length)
      }
    }
  }
  public private(set) var isSubmitting = false
  public private(set) var errorMessage: String?

  private let api: any RentacuentaAPI

  public init(api: any RentacuentaAPI) { self.api = api }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  public var isNameValid: Bool { !trimmedName.isEmpty }

  public var isPinConfirmed: Bool { PIN.isValid(pin) && pin == pinConfirmation }

  /// Hint under the PIN fields, only once both have 6 digits.
  public var pinMismatch: Bool {
    PIN.isValid(pin) && pinConfirmation.count == PIN.length && pin != pinConfirmation
  }

  public var canSubmit: Bool {
    isNameValid && Phone.isValid(phone) && isPinConfirmed && !isSubmitting
  }

  public func submit() async -> AuthSuccess? {
    guard canSubmit else { return nil }
    isSubmitting = true
    errorMessage = nil
    defer { isSubmitting = false }
    do {
      return try await api.signUp(phone: phone, name: trimmedName, pin: pin)
    } catch {
      errorMessage = Messages.forError(error)
      return nil
    }
  }
}
