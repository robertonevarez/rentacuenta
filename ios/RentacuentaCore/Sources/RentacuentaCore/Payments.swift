import Foundation

public enum AttemptKind: String, Decodable, Sendable {
  case push, qr
}

/// A CoDi® request starts `created`, turns `pending` (with `expiresAt`, and `qrString` for a QR) once
/// Pey accepts it, and ends `paid`, `expired` or `failed`.
public enum AttemptStatus: String, Decodable, Sendable {
  case created, pending, paid, expired, failed

  public var isOpen: Bool { self == .created || self == .pending }
}

/// One CoDi® request, from `attempts.get`.
public struct PaymentAttempt: Decodable, Sendable, Equatable, Identifiable {
  public let id: String
  public let kind: AttemptKind
  public let status: AttemptStatus
  public let qrString: String?
  public let expiresAt: Date?
  public let failureCode: String?
  public let amountCentavos: Int
  public let chargeId: String
  public let chargeStatus: ChargeStatus?
  public let tenantName: String
  public let unitLabel: String
  /// When CoDi® confirmed the payment; older backends don't send it.
  public let paidAt: Date?

  public init(
    id: String, kind: AttemptKind, status: AttemptStatus, qrString: String? = nil, expiresAt: Date? = nil,
    failureCode: String? = nil, amountCentavos: Int, chargeId: String, chargeStatus: ChargeStatus? = nil,
    tenantName: String = "", unitLabel: String = "", paidAt: Date? = nil
  ) {
    self.id = id
    self.kind = kind
    self.status = status
    self.qrString = qrString
    self.expiresAt = expiresAt
    self.failureCode = failureCode
    self.amountCentavos = amountCentavos
    self.chargeId = chargeId
    self.chargeStatus = chargeStatus
    self.tenantName = tenantName
    self.unitLabel = unitLabel
    self.paidAt = paidAt
  }

  enum CodingKeys: String, CodingKey {
    case id = "_id", kind, status, qrString, expiresAt, failureCode, amountCentavos, chargeId, chargeStatus,
      tenantName, unitLabel, paidAt
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    kind = AttemptKind(rawValue: try c.decode(String.self, forKey: .kind)) ?? .push
    // A status this build doesn't know yet is treated as still open, so the sheet keeps waiting.
    status = AttemptStatus(rawValue: try c.decode(String.self, forKey: .status)) ?? .pending
    qrString = try c.decodeIfPresent(String.self, forKey: .qrString)
    expiresAt = try c.wireDateIfPresent(.expiresAt)
    failureCode = try c.decodeIfPresent(String.self, forKey: .failureCode)
    amountCentavos = try c.wireIntIfPresent(.amountCentavos) ?? 0
    chargeId = try c.decodeIfPresent(String.self, forKey: .chargeId) ?? ""
    chargeStatus = try c.decodeIfPresent(String.self, forKey: .chargeStatus).flatMap(ChargeStatus.init)
    tenantName = try c.decodeIfPresent(String.self, forKey: .tenantName) ?? ""
    unitLabel = try c.decodeIfPresent(String.self, forKey: .unitLabel) ?? ""
    paidAt = try c.wireDateIfPresent(.paidAt)
  }

  /// Paid as soon as either the attempt or its charge says so (a webhook may mark the charge first).
  public var isPaid: Bool { status == .paid || chargeStatus == .paid }
}

/// The result of `payments.cobrarAhora` and `payments.pagarPush`.
public struct AttemptCreated: Decodable, Sendable, Equatable {
  public let attemptId: String
}

/// The charge a "Cobrar ahora" or "Pagar" sheet is about.
public struct PaymentTarget: Sendable, Equatable, Identifiable {
  public let chargeId: String
  public let amountCentavos: Int
  public let period: String
  /// The tenant when collecting; the landlord when paying.
  public let name: String
  /// The tenant's celular when collecting; your own when paying.
  public let phone: String
  /// The rented property ("Depto 3").
  public let unitLabel: String
  public let latestAttempt: AttemptSummary?
  /// An extra's name ("Agua"); nil for rent.
  public let extraLabel: String?

  public var id: String { chargeId }
  public var isExtra: Bool { extraLabel != nil }

  public init(
    chargeId: String, amountCentavos: Int, period: String, name: String, phone: String = "", unitLabel: String = "",
    latestAttempt: AttemptSummary? = nil, extraLabel: String? = nil
  ) {
    self.chargeId = chargeId
    self.amountCentavos = amountCentavos
    self.period = period
    self.name = name
    self.phone = phone
    self.unitLabel = unitLabel
    self.latestAttempt = latestAttempt
    self.extraLabel = extraLabel
  }

  public init(charge: LeaseCharge, name: String, phone: String = "", unitLabel: String = "") {
    self.init(
      chargeId: charge.id, amountCentavos: charge.amountCentavos, period: charge.period, name: name, phone: phone,
      unitLabel: unitLabel, latestAttempt: charge.latestAttempt, extraLabel: charge.isExtra ? charge.title : nil)
  }
}

/// A paid charge's receipt, from `receipts.get`.
public struct Receipt: Decodable, Sendable, Equatable {
  public let folio: String
  public let landlordName: String
  public let tenantName: String
  public let unitLabel: String
  public let period: String
  public let periodLabel: String
  public let amountCentavos: Int
  public let paidAt: Date?
  public let paidDate: String
  /// "codi" or "declared".
  public let paidVia: String
  public let dueDate: String
  public let daysLate: Int?
  public let trackingKey: String?
  public let codiFolio: String?
  public let kind: ChargeKind
  /// What an extra was for ("Depósito en garantía", "Agua"); nil for rent, where the month says it.
  public let concept: String?

  public init(
    folio: String, landlordName: String, tenantName: String, unitLabel: String, period: String,
    periodLabel: String? = nil, amountCentavos: Int, paidAt: Date? = nil, paidDate: String, paidVia: String = "codi",
    dueDate: String, daysLate: Int? = nil, trackingKey: String? = nil, codiFolio: String? = nil,
    kind: ChargeKind = .rent, concept: String? = nil
  ) {
    self.folio = folio
    self.landlordName = landlordName
    self.tenantName = tenantName
    self.unitLabel = unitLabel
    self.period = period
    self.periodLabel = periodLabel ?? MXDate.monthTitle(period)
    self.amountCentavos = amountCentavos
    self.paidAt = paidAt
    self.paidDate = paidDate
    self.paidVia = paidVia
    self.dueDate = dueDate
    self.daysLate = daysLate
    self.trackingKey = trackingKey
    self.codiFolio = codiFolio
    self.kind = kind
    self.concept = concept
  }

  enum CodingKeys: String, CodingKey {
    case folio, landlordName, tenantName, unitLabel, period, periodLabel, amountCentavos, paidAt, paidDate, paidVia,
      dueDate, daysLate, trackingKey, codiFolio, kind, concept
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    folio = try c.decode(String.self, forKey: .folio)
    landlordName = try c.decode(String.self, forKey: .landlordName)
    tenantName = try c.decode(String.self, forKey: .tenantName)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    period = try c.decode(String.self, forKey: .period)
    periodLabel = try c.decodeIfPresent(String.self, forKey: .periodLabel) ?? MXDate.monthTitle(period)
    amountCentavos = try c.wireInt(.amountCentavos)
    paidAt = try c.wireDateIfPresent(.paidAt)
    paidDate = try c.decode(String.self, forKey: .paidDate)
    paidVia = try c.decodeIfPresent(String.self, forKey: .paidVia) ?? "codi"
    dueDate = try c.decode(String.self, forKey: .dueDate)
    daysLate = try c.wireIntIfPresent(.daysLate)
    trackingKey = try c.decodeIfPresent(String.self, forKey: .trackingKey)
    codiFolio = try c.decodeIfPresent(String.self, forKey: .codiFolio)
    kind = try ChargeKind.decode(c, .kind)
    concept = try c.decodeIfPresent(String.self, forKey: .concept)
  }

  /// "Noviembre 2026"
  public var monthText: String { periodLabel.prefix(1).uppercased(with: Money.locale) + periodLabel.dropFirst() }

  /// An extra's receipt names what it was for instead of a month.
  private var extraConcept: String? { kind == .extra ? concept ?? "Otro cobro" : nil }

  /// "Recibo de renta", or "Recibo de pago" for an extra.
  public var title: String { extraConcept == nil ? "Recibo de renta" : "Recibo de pago" }

  /// The line under the title: "Depto 3 · Noviembre 2026" or "Depto 3 · Depósito en garantía".
  public var subtitle: String { "\(unitLabel) · \(extraConcept ?? monthText)" }

  /// "Pagado con CoDi®" or "Pagado sin CoDi®".
  public var methodText: String { paidVia == "declared" ? "Pagado sin CoDi®" : "Pagado con CoDi®" }

  /// The labeled lines of the printed receipt, in order. Optional CoDi® details appear only when present.
  public var lines: [ReceiptLine] {
    var lines = [
      ReceiptLine("Folio", folio),
      ReceiptLine("Pagó", tenantName),
      ReceiptLine("Recibió", landlordName),
      ReceiptLine("Propiedad", unitLabel),
      extraConcept.map { ReceiptLine("Concepto", $0) } ?? ReceiptLine("Mes", monthText),
      ReceiptLine("Monto", Money.format(centavos: amountCentavos)),
      ReceiptLine("Fecha de pago", MXDate.long(paidDate)),
      ReceiptLine("Forma de pago", methodText),
    ]
    if let trackingKey, !trackingKey.isEmpty { lines.append(ReceiptLine("Clave de rastreo", trackingKey)) }
    if let codiFolio, !codiFolio.isEmpty { lines.append(ReceiptLine("Folio CoDi®", codiFolio)) }
    return lines
  }

  /// "Recibo-RC-0042.pdf", safe for a file name.
  public var fileName: String {
    let safe = folio.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" }
    return "Recibo-\(String(safe)).pdf"
  }
}

public struct ReceiptLine: Sendable, Equatable, Identifiable {
  public let label: String
  public let value: String
  public var id: String { label }

  public init(_ label: String, _ value: String) {
    self.label = label
    self.value = value
  }
}
