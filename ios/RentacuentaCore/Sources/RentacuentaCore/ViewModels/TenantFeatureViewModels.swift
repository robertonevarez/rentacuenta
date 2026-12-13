import Foundation
import Observation

/// The "Puntaje" tab: the signed-in person's rent score across every rental they pay, its way to the
/// next tier, the one next step, how it changed, and the ways into the lender report, the formula
/// and the lender links. Someone who pays no rent gets the explainer with the sample instead.
@MainActor
@Observable
public final class ScoreViewModel {
  public enum Content: Equatable, Sendable {
    case loading
    /// No rental is linked to this celular (a landlord, or nobody yet): the explainer and the sample.
    case noRentals
    /// Rentals exist but no month counts yet (none paid with CoDi® or past its grace days).
    case noMonths
    case score
  }

  public internal(set) var score: MyScore?
  /// `reports.sample`, for the explainer and the first-month state.
  public internal(set) var sample: LenderReport?
  public private(set) var errorMessage: String?
  /// The lender links listed on the page; the same model drives each link's detail.
  public let shares: ShareLinksViewModel

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) {
    self.session = session
    self.shares = ShareLinksViewModel(session: session)
  }

  public var content: Content {
    guard let score else { return .loading }
    if score.score != nil { return .score }
    return score.hasRentals ? .noMonths : .noRentals
  }

  /// A lender link needs at least one counted month (`SIN_HISTORIAL` otherwise).
  public var canShare: Bool { score?.score != nil }

  public var activeLinks: [ShareLinkItem] { shares.activeLinks }
  /// The "Enlaces" row shows once any link was made, active or not.
  public var showsLinksRow: Bool { !(shares.links ?? []).isEmpty }
  /// The "Enlaces" row's trailing value: "2 activos", "1 activo", or nil with none active.
  public var linksValue: String? {
    switch activeLinks.count {
    case 0: return nil
    case 1: return "1 activo"
    case let n: return "\(n) activos"
    }
  }

  /// The bar to the next tier, for someone with rentals (with or without a counted month).
  public var progress: ScoreProgress? {
    guard let score, score.hasRentals else { return nil }
    return score.progress
  }

  /// The sample's bar, for the explainer.
  public var sampleProgress: ScoreProgress? {
    sample.map { ScoreProgress(score: $0.score, monthsCounted: $0.monthsCounted) }
  }

  /// The one next step under the hero ("Paga hoy y llegas a 83.0"), with or without a score yet.
  public var nextStepLine: String? {
    guard let score, score.hasRentals else { return nil }
    return score.nextStepLine
  }

  /// What a bank or a lender would see from a link made now. Nil until a month counts.
  public func reportPreview(tenantName: String) -> LenderReport? {
    guard let score, score.score != nil else { return nil }
    return LenderReport(preview: score, tenantName: tenantName)
  }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    queries.add(session.api.myScore(token: session.token), onValue: { [weak self] in self?.score = $0 }, onError: fail)
    queries.add(session.api.sampleReport(), onValue: { [weak self] in self?.sample = $0 }, onError: fail)
    shares.start()
  }

  public func stop() {
    queries.cancel()
    shares.stop()
  }
}
/// "Compartir con un banco o una financiera": the lender links the person made, newest first.
@MainActor
@Observable
public final class ShareLinksViewModel {
  public internal(set) var links: [ShareLinkItem]?
  public internal(set) var score: MyScore?
  public private(set) var revokingId: String?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public var isLoaded: Bool { links != nil && score != nil }
  public var activeLinks: [ShareLinkItem] { (links ?? []).filter { $0.status == .active } }
  public var pastLinks: [ShareLinkItem] { (links ?? []).filter { $0.status != .active } }

  /// False while no month counts: creating would fail with `SIN_HISTORIAL`.
  public var hasHistory: Bool { score?.score != nil }

  public func link(id: String) -> ShareLinkItem? { links?.first { $0.id == id } }

  public func start() {
    guard !queries.isRunning else { return }
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    errorMessage = nil
    queries.add(api.shareLinks(token: token), onValue: { [weak self] in self?.links = $0 }, onError: fail)
    queries.add(api.myScore(token: token), onValue: { [weak self] in self?.score = $0 }, onError: fail)
  }

  public func stop() { queries.cancel() }

  /// "Desactivar enlace". Returns whether it worked.
  public func revoke(_ linkId: String) async -> Bool {
    guard revokingId == nil else { return false }
    revokingId = linkId
    errorMessage = nil
    defer { revokingId = nil }
    do {
      try await session.api.revokeShareLink(token: session.token, shareLinkId: linkId)
      return true
    } catch {
      errorMessage = session.onError(error)
      return false
    }
  }
}

/// A new lender link: an optional label, then the consent text and its explicit acceptance.
@MainActor
@Observable
public final class NewShareLinkViewModel {
  public enum Step: Hashable, CaseIterable, Sendable { case label, consent }

  public static let maxLabel = TextLimit.shareLabel

  public var label = "" { didSet { if label != oldValue { clearError() } } }
  /// Starts off on every new link; the person turns it on after reading `consent`.
  public var accepted = false { didSet { if accepted != oldValue { clearError() } } }
  public internal(set) var consent: ShareConsent?
  public private(set) var isCreating = false
  public private(set) var created: ShareLinkCreated?
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()
  public private(set) var errorStep: Step?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  private var trimmedLabel: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }

  public var isLabelValid: Bool { TextLimit.fits(label, Self.maxLabel) }

  public var labelHint: String? { TextLimit.hint(label, Self.maxLabel) }

  public var canCreate: Bool { consent != nil && accepted && isLabelValid && !isCreating }

  public func canContinue(_ step: Step) -> Bool {
    switch step {
    case .label: return isLabelValid
    case .consent: return canCreate
    }
  }

  public func footerError(for step: Step) -> String? {
    guard let errorMessage else { return nil }
    if errorStep == step || step == .consent { return errorMessage }
    return nil
  }

  /// The consent text failed to load; the sheet offers "Reintentar" instead of loading for good.
  public var loadFailedMessage: String? { consent == nil ? errorMessage : nil }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    errorStep = nil
    queries.add(
      session.api.shareConsent(), onValue: { [weak self] in self?.consent = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }

  private func clearError() {
    guard !isCreating else { return }
    errorMessage = nil
    errorStep = nil
  }

  public func create() async -> ShareLinkCreated? {
    guard canCreate else { return nil }
    isCreating = true
    errorMessage = nil
    errorStep = nil
    defer { isCreating = false }
    do {
      let link = try await session.api.createShareLink(
        token: session.token, label: trimmedLabel.isEmpty ? nil : trimmedLabel)
      created = link
      outcomes.succeed()
      return link
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      switch (error as? APIError)?.code {
      case "CONSENTIMIENTO_REQUERIDO":
        accepted = false
        errorStep = .consent
      case "DATOS_INVALIDOS": errorStep = .label
      default: errorStep = nil
      }
      return nil
    }
  }
}

/// A tenant invites the landlord who doesn't use the app yet: their celular, optional name, the
/// unit, the rent, the pay day and the start date, one question per screen.
@MainActor
@Observable
public final class InviteLandlordViewModel {
  public enum Step: Hashable, CaseIterable, Sendable { case phone, name, unit, rent, dueDay, startDate }

  public static let maxRentCentavos = NewRentalViewModel.maxRentCentavos

  public var phone = "" {
    didSet {
      if phone != Phone.input(phone) { phone = Phone.input(phone) }
      if phone != oldValue { answerChanged() }
    }
  }
  public var landlordName = "" { didSet { if landlordName != oldValue { answerChanged() } } }
  public var unitLabel = "" { didSet { if unitLabel != oldValue { answerChanged() } } }
  public var rentText = "" { didSet { if rentText != oldValue { answerChanged() } } }
  public var dueDay: Int {
    didSet {
      guard dueDay != oldValue else { return }
      clampStart()
      answerChanged()
    }
  }
  /// "YYYY-MM-DD", never before `earliestStart` nor after `latestStart`.
  public var startDate: String { didSet { if startDate != oldValue { answerChanged() } } }
  /// The backend's date, or the phone's until it arrives.
  public internal(set) var today: String {
    didSet {
      guard today != oldValue else { return }
      // The suggested pay day follows the server's date until someone picks one.
      let suggested = min(Int(today.suffix(2)) ?? 1, 28)
      if dueDay == min(Int(oldValue.suffix(2)) ?? 1, 28) { dueDay = suggested }
      clampStart()
    }
  }

  public private(set) var isSaving = false
  public private(set) var created: InviteCreated?
  public private(set) var errorMessage: String?
  public private(set) var outcomes = SubmitOutcomes()
  public private(set) var errorStep: Step?

  private let session: SessionContext
  private let ownPhone: String?
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext, ownPhone: String? = nil, today: Date = Date()) {
    self.session = session
    self.ownPhone = ownPhone
    let todayString = MXDate.provisionalToday(now: today)
    self.today = todayString
    let day = min(MXDate.day(of: today), 28)
    self.dueDay = day
    self.startDate = MXDate.earliestStart(today: todayString, dueDay: day)
  }

  // MARK: Answers

  public var isOwnPhone: Bool { Phone.isValid(phone) && Phone.normalize(phone) == ownPhone }

  public var phoneHint: String? {
    if isOwnPhone { return Messages.ownPhoneLandlord }
    return Messages.phoneHint(for: phone)
  }

  public var isPhoneUsable: Bool { Phone.isValid(phone) && !isOwnPhone }

  public var isNameValid: Bool { TextLimit.fits(landlordName, TextLimit.personName) }
  public var nameHint: String? { TextLimit.hint(landlordName, TextLimit.personName) }

  public var isUnitValid: Bool { TextLimit.length(unitLabel) > 0 && TextLimit.fits(unitLabel, TextLimit.unitLabel) }
  public var unitHint: String? { TextLimit.hint(unitLabel, TextLimit.unitLabel) }

  public var rentCentavos: Int? {
    guard let c = Money.parsePesos(rentText), c > 0, c <= Self.maxRentCentavos else { return nil }
    return c
  }

  public var rentHint: String? { Messages.rentHint(rentText, max: Self.maxRentCentavos) }

  /// Today, or the 1st of next month once this month's pay day has passed.
  public var earliestStart: String { MXDate.earliestStart(today: today, dueDay: dueDay) }
  public var latestStart: String { MXDate.adding(days: 366, to: today) }

  public var isStartValid: Bool {
    MXDate.date(from: startDate) != nil && startDate >= earliestStart && startDate <= latestStart
  }

  /// "El primer pago vence el 5 dic."
  public var firstChargeText: String {
    var due = MXDate.dueDate(period: MXDate.period(of: startDate), dueDay: dueDay)
    if due < startDate { due = MXDate.dueDate(period: MXDate.addingMonths(1, to: MXDate.period(of: startDate)), dueDay: dueDay) }
    return "El primer pago vence el \(MXDate.short(due))."
  }

  public var canSave: Bool {
    isPhoneUsable && isNameValid && isUnitValid && rentCentavos != nil && (1...31).contains(dueDay) && isStartValid
      && !isSaving
  }

  public func canContinue(_ step: Step) -> Bool {
    switch step {
    case .phone: return isPhoneUsable
    case .name: return isNameValid
    case .unit: return isUnitValid
    case .rent: return rentCentavos != nil
    case .dueDay: return (1...31).contains(dueDay)
    case .startDate: return canSave
    }
  }

  /// The error on the step where its answer is typed, and on the last step with where to go back to.
  public func footerError(for step: Step) -> String? {
    guard let errorMessage else { return nil }
    if errorStep == step { return errorMessage }
    guard step == .startDate else { return nil }
    switch errorStep {
    case .phone?: return "\(errorMessage) Regresa al celular de tu arrendador."
    default: return errorMessage
    }
  }

  private func clampStart() {
    if startDate < earliestStart { startDate = earliestStart }
    if startDate > latestStart { startDate = latestStart }
  }

  private func answerChanged() {
    guard !isSaving else { return }
    errorMessage = nil
    errorStep = nil
  }

  // MARK: Live data and saving

  public func start() {
    guard !queries.isRunning else { return }
    queries.add(
      session.api.today(token: session.token), onValue: { [weak self] in self?.today = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }

  public func save() async -> InviteCreated? {
    guard canSave, let rent = rentCentavos else { return nil }
    isSaving = true
    errorMessage = nil
    errorStep = nil
    defer { isSaving = false }
    let name = landlordName.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      let invite = try await session.api.createInvite(
        token: session.token,
        invite: NewInvite(
          landlordPhone: Phone.normalize(phone), landlordName: name.isEmpty ? nil : name,
          unitLabel: unitLabel.trimmingCharacters(in: .whitespacesAndNewlines), rentCentavos: rent, dueDay: dueDay,
          startDate: startDate))
      created = invite
      outcomes.succeed()
      return invite
    } catch {
      errorMessage = session.onError(error)
      outcomes.fail()
      switch (error as? APIError)?.code {
      case "TELEFONO_PROPIO":
        // The shared message asks for the tenant's celular; here it is the landlord's.
        errorMessage = Messages.ownPhoneLandlord
        errorStep = .phone
      case "TELEFONO_INVALIDO": errorStep = .phone
      default: errorStep = nil
      }
      return nil
    }
  }

  /// The text the share sheet sends with the invite link.
  public static func shareText(url: String) -> String {
    "Hola, quiero pagarte la renta con CoDi® en rentacuenta. Acepta mi invitación aquí: \(url)"
  }
}

/// The invites the signed-in tenant sent, newest first, with "Cancelar invitación" on pending ones.
@MainActor
@Observable
public final class SentInvitesViewModel {
  public internal(set) var invites: [SentInvite]?
  public private(set) var revokingId: String?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) { self.session = session }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    queries.add(
      session.api.sentInvites(token: session.token), onValue: { [weak self] in self?.invites = $0 },
      onError: { [weak self] in self?.errorMessage = self?.session.onError($0) })
  }

  public func stop() { queries.cancel() }

  public func revoke(_ inviteId: String) async -> Bool {
    guard revokingId == nil else { return false }
    revokingId = inviteId
    errorMessage = nil
    defer { revokingId = nil }
    do {
      try await session.api.revokeInvite(token: session.token, inviteId: inviteId)
      return true
    } catch {
      errorMessage = session.onError(error)
      return false
    }
  }
}
