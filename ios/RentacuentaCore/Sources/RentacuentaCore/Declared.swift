import Foundation

/// How a landlord says a rent paid outside CoDi® arrived.
public enum DeclaredMethod: String, Decodable, Sendable, CaseIterable, Identifiable {
  case efectivo, transferencia, otro

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .efectivo: return "Efectivo"
    case .transferencia: return "Transferencia"
    case .otro: return "Otro"
    }
  }
}

/// The landlord's active "Pagado sin CoDi®" declaration of a charge.
public struct Declaration: Decodable, Sendable, Equatable {
  public let paidDate: String
  public let method: DeclaredMethod
  public let note: String?
  public let declaredAt: Date

  public init(paidDate: String, method: DeclaredMethod, note: String? = nil, declaredAt: Date) {
    self.paidDate = paidDate
    self.method = method
    self.note = note
    self.declaredAt = declaredAt
  }

  enum CodingKeys: String, CodingKey { case paidDate, method, note, declaredAt }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    paidDate = try c.decode(String.self, forKey: .paidDate)
    method = DeclaredMethod(rawValue: try c.decode(String.self, forKey: .method)) ?? .otro
    note = try c.decodeIfPresent(String.self, forKey: .note)
    declaredAt = try c.wireDateIfPresent(.declaredAt) ?? Date(timeIntervalSince1970: 0)
  }
}

/// One charge for its landlord, from `charges.getForLandlord`: the Cobros row plus the lease state,
/// grace end and the active declaration.
public struct ChargeDetail: Decodable, Sendable, Equatable, Identifiable {
  public let row: ChargeRow
  public let leaseActive: Bool
  public let graceEndDate: String
  public let daysLate: Int?
  /// Present only while the charge is paid with `paidVia: "declared"`.
  public let declared: Declaration?

  public var id: String { row.id }

  public init(row: ChargeRow, leaseActive: Bool = true, graceEndDate: String, daysLate: Int? = nil, declared: Declaration? = nil) {
    self.row = row
    self.leaseActive = leaseActive
    self.graceEndDate = graceEndDate
    self.daysLate = daysLate
    self.declared = declared
  }

  enum CodingKeys: String, CodingKey { case leaseActive, graceEndDate, daysLate, declared }

  public init(from decoder: Decoder) throws {
    row = try ChargeRow(from: decoder)
    let c = try decoder.container(keyedBy: CodingKeys.self)
    leaseActive = try c.decodeIfPresent(Bool.self, forKey: .leaseActive) ?? true
    graceEndDate = try c.decodeIfPresent(String.self, forKey: .graceEndDate) ?? MXDate.adding(days: 3, to: row.dueDate)
    daysLate = try c.wireIntIfPresent(.daysLate)
    declared = try c.decodeIfPresent(Declaration.self, forKey: .declared)
  }

  public var isPaid: Bool { row.status == .paid }
  public var isDeclared: Bool { isPaid && row.paidVia == "declared" }
}

/// The result of `declared.declare`.
struct DeclaredCreated: Decodable, Sendable {
  let declaredPaymentId: String
}

/// The result of `declared.undo`.
struct UndoResult: Decodable, Sendable {
  let status: ChargeStatus
}
