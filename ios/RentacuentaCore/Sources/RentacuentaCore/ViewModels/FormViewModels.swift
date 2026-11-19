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
    return !l.isEmpty && l.count <= 80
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

  public init(session: SessionContext) { self.session = session }

  public var phoneHint: String? {
    guard !phone.isEmpty, !Phone.isValid(phone) else { return nil }
    if phone.count == Phone.length { return "Los números de México no empiezan con 0 ni 1." }
    return "El teléfono lleva 10 dígitos. Llevas \(phone.count)."
  }

  public var isNameValid: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  public var canSave: Bool { isNameValid && Phone.isValid(phone) && !isSaving }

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

@MainActor
@Observable
public final class AddLeaseViewModel {
  public var units: [UnitItem] = [] { didSet { loaded.insert(.units); autoselect() } }
  public var tenants: [TenantItem] = [] { didSet { loaded.insert(.tenants); autoselect() } }
  public var accounts: [BankAccount] = [] { didSet { loaded.insert(.accounts); autoselect() } }

  private enum Source { case units, tenants, accounts }
  private var loaded: Set<Source> = []
  /// True once units, tenants and accounts have each arrived, so an empty list means "none yet"
  /// rather than "still loading".
  public var isLoaded: Bool { loaded.count == 3 }

  public var unitId: String?
  public var tenantId: String?
  public var bankAccountId: String?
  public var rentText = ""
  public var dueDay: Int
  public var startDate: Date

  public private(set) var isSaving = false
  public private(set) var errorMessage: String?

  public static let maxRentCentavos = 100_000_000

  private let session: SessionContext
  @ObservationIgnored private var tasks: [Task<Void, Never>] = []

  public init(session: SessionContext, today: Date = Date()) {
    self.session = session
    self.startDate = today
    self.dueDay = min(MXDate.day(of: today), 28)
  }

  public var availableUnits: [UnitItem] { units.filter { !$0.archived && $0.activeLeaseId == nil } }
  public var usableAccounts: [BankAccount] { accounts.filter { $0.status.isUsable } }

  public var rentCentavos: Int? {
    guard let c = Money.parsePesos(rentText), c > 0, c <= Self.maxRentCentavos else { return nil }
    return c
  }

  public var rentHint: String? {
    guard !rentText.isEmpty else { return nil }
    return rentCentavos == nil ? "Escribe la renta en pesos, por ejemplo 12500." : nil
  }

  /// What is still missing before a lease can be created, in order.
  public var missingPrerequisite: String? {
    if usableAccounts.isEmpty { return "Primero agrega tu CLABE para recibir la renta." }
    if availableUnits.isEmpty { return "Agrega una unidad libre antes de crear el contrato." }
    if tenants.isEmpty { return "Agrega a tu inquilino antes de crear el contrato." }
    return nil
  }

  public var draft: NewLease? {
    guard let unitId, availableUnits.contains(where: { $0.id == unitId }),
      let tenantId, tenants.contains(where: { $0.id == tenantId }),
      let bankAccountId, usableAccounts.contains(where: { $0.id == bankAccountId }),
      let rent = rentCentavos, (1...31).contains(dueDay)
    else { return nil }
    return NewLease(
      unitId: unitId, tenantId: tenantId, bankAccountId: bankAccountId, rentCentavos: rent, dueDay: dueDay,
      startDate: MXDate.string(from: startDate))
  }

  public var canSave: Bool { draft != nil && !isSaving }

  private func autoselect() {
    if unitId == nil || !availableUnits.contains(where: { $0.id == unitId }) {
      unitId = availableUnits.count == 1 ? availableUnits[0].id : nil
    }
    if tenantId == nil || !tenants.contains(where: { $0.id == tenantId }) {
      tenantId = tenants.count == 1 ? tenants[0].id : nil
    }
    if bankAccountId == nil || !usableAccounts.contains(where: { $0.id == bankAccountId }) {
      bankAccountId = usableAccounts.first?.id
    }
  }

  public func start() {
    guard tasks.isEmpty else { return }
    let api = session.api, token = session.token
    tasks = [
      Task { [weak self] in
        do { for try await v in api.units(token: token) { self?.units = v } } catch { self?.fail(error) }
      },
      Task { [weak self] in
        do { for try await v in api.tenants(token: token) { self?.tenants = v } } catch { self?.fail(error) }
      },
      Task { [weak self] in
        do { for try await v in api.bankAccounts(token: token) { self?.accounts = v } } catch { self?.fail(error) }
      },
    ]
  }

  public func stop() {
    tasks.forEach { $0.cancel() }
    tasks = []
  }

  private func fail(_ error: Error) {
    guard !(error is CancellationError) else { return }
    errorMessage = session.onError(error)
  }

  public func save() async -> String? {
    guard let draft, !isSaving else { return nil }
    isSaving = true
    errorMessage = nil
    defer { isSaving = false }
    do {
      return try await session.api.createLease(token: session.token, lease: draft)
    } catch {
      errorMessage = session.onError(error)
      return nil
    }
  }
}
