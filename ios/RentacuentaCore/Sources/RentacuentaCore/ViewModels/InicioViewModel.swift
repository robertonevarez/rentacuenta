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
  public private(set) var errorMessage: String?

  private let session: SessionContext
  @ObservationIgnored private let queries = LiveQueries()

  public init(session: SessionContext) {
    self.session = session
    self.cobros = CobrosViewModel(session: session)
  }

  /// Has a CLABE, a unit or a lease: Cobros shows, as setup steps or as the ledger.
  public var collects: Bool { me?.isLandlord == true }
  public var payingRentals: [TenantRental] { paying ?? [] }
  public var pays: Bool { !payingRentals.isEmpty }

  public var content: Content {
    guard let me, paying != nil else { return .loading }
    if me.isLandlord { return cobros.content == .loading ? .loading : .home }
    return pays ? .home : .choices
  }

  /// The backend's date (the demo can move it), or the phone's before it arrives.
  public var today: String { cobros.page?.today ?? MXDate.string(from: Date()) }

  public func status(of rental: TenantRental) -> RentStatus { rental.status(today: today) }

  public func start() {
    guard !queries.isRunning else { return }
    cobros.start()
    let api = session.api, token = session.token
    let fail: @MainActor (Error) -> Void = { [weak self] in self?.errorMessage = self?.session.onError($0) }
    queries.add(api.me(token: token), onValue: { [weak self] in self?.me = $0 }, onError: fail)
    queries.add(api.tenantRentals(token: token), onValue: { [weak self] in self?.paying = $0 }, onError: fail)
  }

  public func stop() {
    queries.cancel()
    cobros.stop()
  }
}

/// What "Tu renta" says about a rental you pay: the amount, one line, and whether it is late
/// (the one place with color) or already paid.
public struct RentStatus: Equatable, Sendable {
  public let amountCentavos: Int
  public let text: String
  public let isLate: Bool
  public let isPaid: Bool
}

extension TenantRental {
  /// The earliest unpaid charge leads; with none, the last payment and the next due date.
  public func status(today: String) -> RentStatus {
    if let due = charges.filter({ $0.status != .paid }).min(by: { $0.dueDate < $1.dueDate }) {
      let days = MXDate.days(from: due.dueDate, to: today)
      let isLate = due.status == .late || due.status == .expired
      let text: String
      if isLate {
        text = days == 1 ? "1 día tarde" : "\(max(days, 1)) días tarde"
      } else if days == 0 {
        text = "Vence hoy"
      } else {
        text = "\(days > 0 ? "Venció" : "Vence") el \(MXDate.short(due.dueDate))"
      }
      return RentStatus(amountCentavos: due.amountCentavos, text: text, isLate: isLate, isPaid: false)
    }
    let next = MXDate.short(nextDueDate(today: today))
    if let paid = charges.first(where: { $0.status == .paid }) {
      let when = paid.paidDate.map { "Pagada el \(MXDate.short($0))" } ?? "Pagada"
      return RentStatus(
        amountCentavos: paid.amountCentavos, text: "\(when) · la próxima vence el \(next)", isLate: false, isPaid: true)
    }
    return RentStatus(amountCentavos: rentCentavos, text: "Tu primer pago vence el \(next)", isLate: false, isPaid: false)
  }

  /// The month after the newest charge; before any charge, the first due date on or after the start.
  public func nextDueDate(today: String) -> String {
    if let latest = charges.first {
      return MXDate.dueDate(period: MXDate.addingMonths(1, to: latest.period), dueDay: dueDay)
    }
    let from = max(startDate, today)
    let due = MXDate.dueDate(period: MXDate.period(of: from), dueDay: dueDay)
    return due >= from ? due : MXDate.dueDate(period: MXDate.addingMonths(1, to: MXDate.period(of: from)), dueDay: dueDay)
  }
}
