import Foundation
import Observation

/// The "Inicio" tab. One home for everyone: the rent you pay ("Tu renta") above the rents you
/// collect ("Cobros"), each shown only when it applies. Someone with neither picks a start.
@MainActor
@Observable
public final class InicioViewModel {
  public enum Content: Equatable {
    case loading
    /// No rentals either way and no landlord setup: "Cobro una renta" or "Pago una renta".
    case choices
    case home
  }

  public let cobros: CobrosViewModel
  public internal(set) var me: MeInfo?
  public internal(set) var paying: [TenantRental]?
  /// The invites this person sent to a landlord, for the "Invitación enviada" rows.
  public internal(set) var sentInvites: [SentInvite]?
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) {
    self.session = session
    self.cobros = CobrosViewModel(session: session)
  }

  /// Has a CLABE, a unit or a lease: Cobros shows, as setup steps or as the ledger.
  public var collects: Bool { me?.isLandlord == true }
  /// "Tu renta" shows rentals still running, and ended ones while a month is still payable; the rest
  /// are history in Rentas.
  public var payingRentals: [TenantRental] {
    (paying ?? []).filter { $0.isActive || $0.dueCharge != nil || !$0.dueExtras.isEmpty }
  }
  public var pays: Bool { !payingRentals.isEmpty }

  /// "Otros cobros" under "Tu renta": every unpaid extra the tenant can pay, earliest due first. Each
  /// is paid from its own row; the pinned "Pagar" stays the rent's.
  public var dueExtras: [DueExtra] {
    payingRentals.flatMap { rental in rental.dueExtras.map { DueExtra(rental: rental, charge: $0) } }
      .sorted { ($0.charge.dueDate, $0.rental.unitLabel) < ($1.charge.dueDate, $1.rental.unitLabel) }
  }

  /// The line under an extra in "Tu renta": "Depto 3 · vence el 20 nov" or "Depto 3 · 2 días tarde".
  public func detail(for extra: DueExtra) -> RentStatus {
    let status = RentStatus(due: extra.charge, today: today)
    let text = status.text.prefix(1).lowercased() + status.text.dropFirst()
    return RentStatus(
      amountCentavos: status.amountCentavos, text: "\(extra.rental.unitLabel) · \(text)", isLate: status.isLate,
      isPaid: false)
  }

  /// Invites to collect a tenant's rent, waiting for an answer; their count is the Inicio badge.
  public var pendingInvites: [PendingInvite] { me?.pendingInvites ?? [] }

  /// Invites this person sent that the landlord hasn't answered yet, newest first.
  public var pendingSentInvites: [SentInvite] { (sentInvites ?? []).filter { $0.status == .pending } }

  public var content: Content {
    guard let me, paying != nil else { return .loading }
    if me.isLandlord { return cobros.content == .loading ? .loading : .home }
    let waitsForLandlord = me.sentInvitesPending > 0 || !pendingSentInvites.isEmpty
    return pays || !me.pendingInvites.isEmpty || waitsForLandlord ? .home : .choices
  }

  /// The backend's date (the demo can move it), or the phone's before it arrives.
  public var today: String { cobros.page?.today ?? me?.today ?? MXDate.provisionalToday() }

  public func status(of rental: TenantRental) -> RentStatus { rental.status(today: today) }

  public func start() {
    guard !queries.isRunning else { return }
    errorMessage = nil
    cobros.start()
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    queries.add(api.me(token: token), onValue: { [weak self] in self?.me = $0 }, onError: fail)
    queries.add(api.tenantRentals(token: token), onValue: { [weak self] in self?.paying = $0 }, onError: fail)
    queries.add(api.sentInvites(token: token), onValue: { [weak self] in self?.sentInvites = $0 }, onError: fail)
  }

  public func stop() {
    queries.cancel()
    cobros.stop()
  }
}

/// An unpaid extra in "Tu renta", with the rental it belongs to.
public struct DueExtra: Equatable, Sendable, Identifiable {
  public let rental: TenantRental
  public let charge: LeaseCharge
  public var id: String { charge.id }
}

/// What "Tu renta" says about a rental you pay: the amount, one line, and whether it is late
/// (the one place with color) or already paid.
public struct RentStatus: Equatable, Sendable {
  public let amountCentavos: Int
  public let text: String
  public let isLate: Bool
  public let isPaid: Bool
}

extension RentStatus {
  /// An unpaid charge: "Vence el 5 dic", "Vence hoy", "Venció el 5 dic" or "3 días tarde".
  public init(due: LeaseCharge, today: String) {
    let days = MXDate.days(from: due.dueDate, to: today)
    let isLate = due.status == .late
    let text: String
    if isLate {
      text = days == 1 ? "1 día tarde" : "\(max(days, 1)) días tarde"
    } else if days == 0 {
      text = "Vence hoy"
    } else {
      text = "\(days > 0 ? "Venció" : "Vence") el \(MXDate.short(due.dueDate))"
    }
    self.init(amountCentavos: due.amountCentavos, text: text, isLate: isLate, isPaid: false)
  }
}

extension Array where Element == LeaseCharge {
  /// The earliest unpaid charge: the one "Pagar" and "Cobrar ahora" act on first.
  public var firstUnpaid: LeaseCharge? { filter { $0.status != .paid }.min { $0.dueDate < $1.dueDate } }
}

extension TenantRental {
  /// The rent months, newest first; extras never count toward the status, the strip or the score.
  public var rentCharges: [LeaseCharge] { charges.filter { !$0.isExtra } }

  /// The rental's extras, newest due first.
  public var extras: [LeaseCharge] { charges.filter(\.isExtra) }

  /// Unpaid extras the backend still lets the tenant pay, earliest due first.
  public var dueExtras: [LeaseCharge] {
    extras.filter { $0.status != .paid && $0.payable }.sorted { $0.dueDate < $1.dueDate }
  }

  /// The rent "Pagar" pays: the earliest unpaid month the backend still lets the tenant pay.
  public var dueCharge: LeaseCharge? { rentCharges.filter(\.payable).firstUnpaid }

  /// "Terminó el 30 nov" for an ended rental; nil while it runs.
  public var endedText: String? {
    guard !isActive else { return nil }
    return endDate.map { "Terminó el \(MXDate.short($0))" } ?? "Terminó"
  }

  /// The earliest unpaid charge leads; with more than one, the amount is everything owed and the
  /// line counts the months. With none, the last payment and the next due date, or the end of the
  /// rental when no payment is left.
  public func status(today: String) -> RentStatus {
    let charges = rentCharges
    let unpaid = charges.filter { $0.status != .paid }
    if !isActive, dueCharge != nil {
      // An ended rental is never late; it stays in "Tu renta" only for what can still be paid.
      let payable = charges.filter { $0.status != .paid && $0.payable }
      let months = payable.count == 1 ? "1 mes por pagar" : "\(payable.count) meses por pagar"
      return RentStatus(
        amountCentavos: payable.reduce(0) { $0 + $1.amountCentavos }, text: "\(endedText ?? "Terminó") · \(months)",
        isLate: false, isPaid: false)
    }
    if let due = dueCharge {
      let lead = RentStatus(due: due, today: today)
      guard unpaid.count > 1 else { return lead }
      return RentStatus(
        amountCentavos: unpaid.reduce(0) { $0 + $1.amountCentavos },
        text: "\(lead.text) · \(unpaid.count) meses por pagar", isLate: lead.isLate, isPaid: false)
    }
    let nextDate = nextDueDate(today: today)
    let next = MXDate.short(nextDate)
    let ends = endDate.flatMap { nextDate > $0 ? $0 : nil }
    if let paid = charges.first(where: { $0.status == .paid }) {
      let when = paid.paidDate.map { "Pagada el \(MXDate.short($0))" } ?? "Pagada"
      let after = ends.map { "tu renta termina el \(MXDate.short($0))" } ?? "la próxima vence el \(next)"
      return RentStatus(amountCentavos: paid.amountCentavos, text: "\(when) · \(after)", isLate: false, isPaid: true)
    }
    if let ends {
      return RentStatus(
        amountCentavos: rentCentavos, text: "Tu renta termina el \(MXDate.short(ends))", isLate: false, isPaid: false)
    }
    return RentStatus(amountCentavos: rentCentavos, text: "Tu primer pago vence el \(next)", isLate: false, isPaid: false)
  }

  /// The month after the newest charge; before any charge, the first due date on or after the start.
  public func nextDueDate(today: String) -> String {
    if let latest = rentCharges.first {
      return MXDate.dueDate(period: MXDate.addingMonths(1, to: latest.period), dueDay: dueDay)
    }
    let from = max(startDate, today)
    let due = MXDate.dueDate(period: MXDate.period(of: from), dueDay: dueDay)
    return due >= from ? due : MXDate.dueDate(period: MXDate.addingMonths(1, to: MXDate.period(of: from)), dueDay: dueDay)
  }
}
