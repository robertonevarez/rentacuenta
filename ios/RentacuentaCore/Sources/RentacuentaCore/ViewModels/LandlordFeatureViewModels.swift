import Foundation
import Observation

/// One invite to collect a tenant's rent: its terms, "Aceptar" (choosing the CLABE the rent goes
/// to) and "Rechazar".
@MainActor
@Observable
public final class ReceivedInviteViewModel {
  public let inviteId: String
  public internal(set) var invite: ReceivedInvite?
  public private(set) var invitesLoaded = false
  public internal(set) var accounts: [BankAccount]? { didSet { autoselect() } }
  public var bankAccountId: String? {
    // Only a pick clears the error; the list dropping a failed account must not hide why.
    didSet { if bankAccountId != oldValue, isAccountError, !isAutoselecting { errorMessage = nil } }
  }
  private var isAutoselecting = false
  public private(set) var isAccepting = false
  public private(set) var isDeclining = false
  public private(set) var errorMessage: String? { didSet { if errorMessage == nil { isAccountError = false } } }
  /// `errorMessage` is about the chosen CLABE, so it shows under "Cuenta para cobrar".
  public private(set) var isAccountError = false
  public var accountErrorMessage: String? { isAccountError ? errorMessage : nil }
  public var otherErrorMessage: String? { isAccountError ? nil : errorMessage }
  /// The backend's date, or the phone's until it arrives.
  public internal(set) var today = MXDate.provisionalToday()
  /// Set once accepted, so the screen can open the new rental (and play the money haptic).
  public private(set) var acceptedLeaseId: String?
  /// "Aceptar" failures; declining stays silent like every destructive action.
  public private(set) var outcomes = SubmitOutcomes()

  /// True once declined here, so the screen can close instead of reading as gone.
  public private(set) var didDecline = false

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, inviteId: String) {
    self.session = session
    self.inviteId = inviteId
  }

  public var usableAccounts: [BankAccount] { (accounts ?? []).filter { $0.status.isUsable } }
  public var needsAccount: Bool { accounts != nil && usableAccounts.isEmpty }
  public var account: BankAccount? { usableAccounts.first { $0.id == bankAccountId } }

  /// Accepted, declined, revoked or expired since the list showed it.
  public var isGone: Bool { invitesLoaded && !isListed && acceptedLeaseId == nil }
  private var isListed = false

  public var canAccept: Bool { isListed && account != nil && !isAccepting && !isDeclining }

  /// A load that failed before the invite arrived; the screen offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { invite == nil && !isGone ? errorMessage : nil }
  public var isBusy: Bool { isAccepting || isDeclining }

  /// "Empieza el 5 dic", the later of the invite's start and the earliest a rental can start today.
  public var startText: String { startText(today: today) }

  public func startText(today: String) -> String {
    guard let invite else { return "" }
    return MXDate.short(max(invite.startDate, MXDate.earliestStart(today: today, dueDay: invite.dueDay)))
  }

  private func autoselect() {
    isAutoselecting = true
    defer { isAutoselecting = false }
    if bankAccountId == nil || !usableAccounts.contains(where: { $0.id == bankAccountId }) {
      bankAccountId = (usableAccounts.first { $0.status == .active } ?? usableAccounts.first)?.id
    }
  }

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token, id = inviteId
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    errorMessage = nil
    queries.add(
      api.receivedInvites(token: token),
      onValue: { [weak self] invites in
        guard let self else { return }
        // The last copy stays in `invite` so the screen can keep showing it while it turns into a
        // rental or is declined; `isListed` says whether it is still open.
        let match = invites.first { $0.id == id }
        if let match { self.invite = match }
        self.isListed = match != nil
        self.invitesLoaded = true
      }, onError: fail)
    queries.add(api.bankAccounts(token: token), onValue: { [weak self] in self?.accounts = $0 }, onError: fail)
    queries.add(api.today(token: token), onValue: { [weak self] in self?.today = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }

  public func accept() async -> String? {
    guard canAccept, let accountId = account?.id else { return nil }
    isAccepting = true
    errorMessage = nil
    defer { isAccepting = false }
    do {
      let leaseId = try await session.api.acceptInvite(token: session.token, inviteId: inviteId, bankAccountId: accountId)
      acceptedLeaseId = leaseId
      return leaseId
    } catch {
      errorMessage = session.onError(error)
      isAccountError = ["CLABE_DE_PRUEBA", "CUENTA_NO_VALIDA"].contains((error as? APIError)?.code)
      outcomes.fail()
      return nil
    }
  }

  public func decline() async -> Bool {
    guard isListed, !isBusy else { return false }
    isDeclining = true
    errorMessage = nil
    defer { isDeclining = false }
    do {
      try await session.api.declineInvite(token: session.token, inviteId: inviteId)
      didDecline = true
      return true
    } catch {
      errorMessage = session.onError(error)
      return false
    }
  }
}

/// One charge for its landlord, a month of rent or an extra: status, CoDi® request, the "Pagado sin
/// CoDi®" declaration and the form that makes one, and "Eliminar cobro" for an unpaid extra.
@MainActor
@Observable
public final class ChargeDetailViewModel {
  public enum DeclareStep: Hashable, CaseIterable, Sendable { case date, method, note }

  public static let maxNote = TextLimit.note

  public let chargeId: String
  public internal(set) var detail: ChargeDetail?
  /// The charge's lease, for the tenant's celular in "Cobrar ahora".
  public internal(set) var lease: LeaseItem?
  /// The backend's date, or the phone's until it arrives.
  public internal(set) var today: String {
    didSet { if paidDate > today { paidDate = today } }
  }
  public private(set) var errorMessage: String?

  // The declaration form.
  public var paidDate: String { didSet { if paidDate != oldValue { clearDeclareError() } } }
  public var method: DeclaredMethod = .efectivo { didSet { if method != oldValue { clearDeclareError() } } }
  public var note = "" { didSet { if note != oldValue { clearDeclareError() } } }
  public private(set) var isDeclaring = false
  public private(set) var declareError: String?
  public private(set) var declareErrorStep: DeclareStep?
  /// "Marcar como pagado sin CoDi®" saves; undoing and deleting stay silent like every destructive action.
  public private(set) var declareOutcomes = SubmitOutcomes()

  public private(set) var isUndoing = false
  public private(set) var isDeleting = false
  /// Set once "Eliminar cobro" worked; the screen closes.
  public private(set) var didDelete = false
  public private(set) var receiptLoading = false
  @ObservationIgnored private var allLeases: [LeaseItem] = []
  /// Bumped when the open CoDi® request reaches its expiry, so `hasOpenRequest` is read again and
  /// "Marcar como pagado sin CoDi®" appears without any data changing.
  private var expiryTick = 0
  @ObservationIgnored private var expiryTask: Task<Void, Never>?

  private let session: SessionContext
  private let now: () -> Date
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, chargeId: String, now: @escaping () -> Date = { Date() }) {
    self.session = session
    self.chargeId = chargeId
    self.now = now
    let today = MXDate.provisionalToday(now: now())
    self.today = today
    self.paidDate = today
  }

  public var row: ChargeRow? { detail?.row }

  public var isExtra: Bool { row?.isExtra ?? false }

  /// "Noviembre 2026" for rent, "Agua" for an extra.
  public var title: String? { row?.title }

  /// What the screen calls this charge in its sentences: "este mes" or "este cobro".
  private var noun: String { isExtra ? "este cobro" : "este mes" }

  /// "Eliminar cobro": an unpaid extra with no CoDi® request in flight (the backend refuses the rest).
  public var canDelete: Bool {
    guard let detail, detail.row.isExtra else { return false }
    return !detail.isPaid && !hasOpenRequest
  }

  /// A push or QR still open: declaring would fail with `SOLICITUD_PENDIENTE`.
  public var hasOpenRequest: Bool {
    _ = expiryTick
    return row?.latestAttempt?.isOpen(at: now()) ?? false
  }

  /// When the open request expires, the screen needs to look again.
  private func scheduleExpiryRefresh() {
    expiryTask?.cancel()
    expiryTask = nil
    guard let attempt = row?.latestAttempt, attempt.isOpen(at: now()), let expiresAt = attempt.expiresAt else { return }
    let wait = max(expiresAt.timeIntervalSince(now()), 0) + 0.5
    expiryTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled else { return }
      self?.expiryTick += 1
    }
  }

  public var canDeclare: Bool {
    guard let detail else { return false }
    return !detail.isPaid && !hasOpenRequest
  }

  /// "Cobrar ahora" only on an active lease's unpaid charge.
  public var canCollect: Bool {
    guard let detail else { return false }
    return !detail.isPaid && detail.leaseActive
  }

  /// The "Cobrar ahora" sheet's subject, once the charge and its lease have arrived.
  public var paymentTarget: PaymentTarget? {
    guard canCollect, let row, let lease else { return nil }
    return PaymentTarget(
      chargeId: row.id, amountCentavos: row.amountCentavos, period: row.period, name: row.tenantName,
      phone: lease.tenantPhone, unitLabel: row.unitLabel, latestAttempt: row.latestAttempt,
      extraLabel: row.isExtra ? row.title : nil)
  }

  /// Why "Cobrar ahora" is missing on an unpaid month of a rental that ended.
  public var leaseEndedNote: String? {
    guard let detail, !detail.isPaid, !detail.leaseActive else { return nil }
    if let end = lease?.endDate, detail.row.dueDate > end { return "La renta terminó antes de que venciera \(noun)." }
    return "La renta terminó. Tu inquilino todavía puede pagar \(noun) con CoDi®."
  }

  public var isPaidWithCoDi: Bool { (detail?.isPaid ?? false) && !(detail?.isDeclared ?? false) }

  /// The due date under the status line, in the tense the server's date gives: "Vence el 5 dic",
  /// "Vence hoy" or "Venció el 5 dic". Nil when the status line already says it (unpaid, not late).
  public var dueLine: String? {
    guard let detail else { return nil }
    let row = detail.row
    if !detail.isPaid && row.status != .late { return nil }
    let days = MXDate.days(from: row.dueDate, to: today)
    if days == 0 { return "Vence hoy" }
    return "\(days > 0 ? "Venció" : "Vence") el \(MXDate.short(row.dueDate))"
  }

  /// "Pagado el 3 nov", "4 días tarde", "Vence el 5 dic", for the status line.
  public var statusText: String {
    guard let detail else { return "" }
    let row = detail.row
    if detail.isPaid {
      let when = row.paidDate.map { "Pagado el \(MXDate.short($0))" } ?? "Pagado"
      if let late = detail.daysLate, late > 0 { return "\(when) · \(late == 1 ? "1 día tarde" : "\(late) días tarde")" }
      return when
    }
    if row.status == .late {
      let days = detail.daysLate ?? max(MXDate.days(from: row.dueDate, to: today), 1)
      return days == 1 ? "1 día tarde" : "\(days) días tarde"
    }
    let days = MXDate.days(from: row.dueDate, to: today)
    if days == 0 { return "Vence hoy" }
    return "\(days > 0 ? "Venció" : "Vence") el \(MXDate.short(row.dueDate))"
  }

  // MARK: Declaring

  private var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
  public var isNoteValid: Bool { TextLimit.fits(note, Self.maxNote) }
  public var noteHint: String? { TextLimit.hint(note, Self.maxNote) }
  /// The earliest payment date the form offers: the 1st of the month before the charge's month (rent paid
  /// ahead). The backend only refuses dates after today; this keeps typos out of the record.
  public var earliestPaidDate: String {
    guard let period = row?.period else { return "2000-01-01" }
    return MXDate.addingMonths(-1, to: period) + "-01"
  }

  public var isPaidDateValid: Bool {
    MXDate.date(from: paidDate) != nil && paidDate <= today && paidDate >= earliestPaidDate
  }

  public var canSubmitDeclaration: Bool { canDeclare && isPaidDateValid && isNoteValid && !isDeclaring }

  public func canContinue(_ step: DeclareStep) -> Bool {
    switch step {
    case .date: return isPaidDateValid
    case .method: return true
    case .note: return canSubmitDeclaration
    }
  }

  public func declareFooterError(for step: DeclareStep) -> String? {
    guard let declareError else { return nil }
    if declareErrorStep == step || step == .note { return declareError }
    return nil
  }

  /// Starts a fresh form: paid today, cash, no note.
  public func resetDeclaration() {
    paidDate = today
    method = .efectivo
    note = ""
    declareError = nil
    declareErrorStep = nil
  }

  private func clearDeclareError() {
    guard !isDeclaring else { return }
    declareError = nil
    declareErrorStep = nil
  }

  public func declare() async -> Bool {
    guard canSubmitDeclaration else { return false }
    isDeclaring = true
    declareError = nil
    declareErrorStep = nil
    defer { isDeclaring = false }
    do {
      _ = try await session.api.declarePayment(
        token: session.token, chargeId: chargeId, paidDate: paidDate, method: method,
        note: trimmedNote.isEmpty ? nil : trimmedNote)
      declareOutcomes.succeed()
      return true
    } catch {
      declareError = session.onError(error)
      declareOutcomes.fail()
      return false
    }
  }

  public func undo() async -> Bool {
    guard detail?.isDeclared == true, !isUndoing else { return false }
    isUndoing = true
    errorMessage = nil
    defer { isUndoing = false }
    do {
      _ = try await session.api.undoDeclaredPayment(token: session.token, chargeId: chargeId)
      return true
    } catch {
      errorMessage = session.onError(error)
      return false
    }
  }

  /// Deletes an unpaid extra. The live charge goes away with it, so the subscriptions stop first and
  /// only come back when the delete fails. Returns whether it worked.
  public func delete() async -> Bool {
    guard canDelete, !isDeleting else { return false }
    isDeleting = true
    errorMessage = nil
    defer { isDeleting = false }
    queries.cancel()
    do {
      try await session.api.deleteExtraCharge(token: session.token, chargeId: chargeId)
      didDelete = true
      return true
    } catch {
      start()
      errorMessage = session.onError(error)
      return false
    }
  }

  /// The CoDi® receipt, for the PDF; nil (with `errorMessage` set) when it fails.
  public func receipt() async -> Receipt? {
    guard isPaidWithCoDi, !receiptLoading else { return nil }
    receiptLoading = true
    errorMessage = nil
    defer { receiptLoading = false }
    do {
      for try await receipt in session.api.receipt(token: session.token, chargeId: chargeId) { return receipt }
      errorMessage = Messages.generic
    } catch {
      errorMessage = session.onError(error)
    }
    return nil
  }

  // MARK: Live data

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    errorMessage = nil
    queries.add(
      api.chargeDetail(token: token, chargeId: chargeId),
      onValue: { [weak self] detail in
        guard let self else { return }
        self.detail = detail
        self.lease = self.allLeases.first { $0.id == detail.row.leaseId }
        self.scheduleExpiryRefresh()
      }, onError: fail)
    queries.add(api.today(token: token), onValue: { [weak self] in self?.today = $0 }, onError: fail)
    queries.add(
      api.leases(token: token),
      onValue: { [weak self] leases in
        guard let self else { return }
        self.allLeases = leases
        self.lease = leases.first { $0.id == self.detail?.row.leaseId }
      }, onError: fail)
  }

  public func stop() {
    queries.cancel()
    expiryTask?.cancel()
    expiryTask = nil
  }
}

/// "Editar inquilino": the name and celular a landlord keeps for a tenant.
@MainActor
@Observable
public final class EditTenantViewModel {
  public enum Step: Hashable, CaseIterable, Sendable { case name, phone }

  public let tenantId: String
  public let originalName: String
  public let originalPhone: String
  public var name: String { didSet { if name != oldValue { answerChanged() } } }
  public var phone: String {
    didSet {
      if phone != Phone.input(phone) { phone = Phone.input(phone) }
      if phone != oldValue { answerChanged() }
    }
  }
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?
  public private(set) var errorStep: Step?
  public private(set) var outcomes = SubmitOutcomes()

  private let session: SessionContext
  private let ownPhone: String?

  public init(session: SessionContext, tenantId: String, name: String, phone: String, ownPhone: String? = nil) {
    self.session = session
    self.tenantId = tenantId
    self.originalName = name
    self.originalPhone = phone
    self.name = name
    self.phone = phone
    self.ownPhone = ownPhone
  }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  public var isNameValid: Bool { !trimmedName.isEmpty && TextLimit.fits(name, TextLimit.personName) }
  public var nameHint: String? { TextLimit.hint(name, TextLimit.personName) }
  public var nameChanged: Bool { trimmedName != originalName }
  public var phoneChanged: Bool { Phone.normalize(phone) != originalPhone }
  public var isOwnPhone: Bool { Phone.isValid(phone) && Phone.normalize(phone) == ownPhone }

  public var phoneHint: String? {
    if isOwnPhone { return Messages.ownPhone }
    return Messages.phoneHint(for: phone)
  }

  /// Shown under the celular once it differs from the saved one.
  public var phoneChangeNote: String? {
    guard phoneChanged, Phone.isValid(phone) else { return nil }
    return "Los pagos de esta renta y su historial pasan al nuevo celular. El número anterior deja de verlos."
  }

  public var canSave: Bool {
    isNameValid && Phone.isValid(phone) && !isOwnPhone && (nameChanged || phoneChanged) && !isSaving
  }

  public func canContinue(_ step: Step) -> Bool {
    switch step {
    case .name: return isNameValid
    case .phone: return canSave
    }
  }

  public func footerError(for step: Step) -> String? {
    guard let errorMessage else { return nil }
    if errorStep == step { return errorMessage }
    guard step == .phone else { return nil }
    return errorStep == .name ? "\(errorMessage) Regresa al nombre." : errorMessage
  }

  private func answerChanged() {
    guard !isSaving else { return }
    errorMessage = nil
    errorStep = nil
  }

  /// Sends only what changed. Returns whether it worked.
  public func save() async -> Bool {
    guard canSave else { return false }
    isSaving = true
    errorMessage = nil
    errorStep = nil
    defer { isSaving = false }
    do {
      try await session.api.updateTenant(
        token: session.token, tenantId: tenantId, name: nameChanged ? trimmedName : nil,
        phone: phoneChanged ? Phone.normalize(phone) : nil)
      outcomes.succeed()
      return true
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      switch (error as? APIError)?.code {
      case "TELEFONO_INVALIDO", "TELEFONO_PROPIO", "INQUILINO_EXISTE": errorStep = .phone
      case "DATOS_INVALIDOS": errorStep = nameChanged && !isNameValid ? .name : nil
      default: errorStep = nil
      }
      return false
    }
  }
}
