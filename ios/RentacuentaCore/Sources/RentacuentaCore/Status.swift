import Foundation

public enum StatusTone: Sendable, Equatable {
  case success, warning, danger, neutral
}

/// Charge status as the word the person sees. Color is never the only signal.
public enum Badge: Sendable, Equatable {
  case paid, paidDeclared, pending, late

  public init(status: ChargeStatus, paidVia: String?) {
    switch status {
    case .paid: self = paidVia == "declared" ? .paidDeclared : .paid
    case .late: self = .late
    case .scheduled, .sent, .expired: self = .pending
    }
  }

  public var label: String {
    switch self {
    case .paid: return "Pagado"
    case .paidDeclared: return "Pagado · sin CoDi®"
    case .pending: return "Pendiente"
    case .late: return "Atrasado"
    }
  }

  public var tone: StatusTone {
    switch self {
    case .paid, .paidDeclared: return .success
    case .pending: return .warning
    case .late: return .danger
    }
  }
}
