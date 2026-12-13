import Foundation

/// The text tabs at the top of Inicio: "Este mes" (the home as it is) and "Historial" (the landlord's
/// month-by-month history, inline). Shown only to someone who collects rent and has an earlier month
/// to look back on; everyone else sees Inicio without tabs.
public enum InicioTab: String, CaseIterable, Sendable {
  case month
  case history

  public var title: String {
    switch self {
    case .month: return "Este mes"
    case .history: return "Historial"
    }
  }
}

/// What Inicio's list shows, top to bottom, so the screen can ask which part goes on which tab.
public enum InicioSection: CaseIterable, Sendable {
  /// CoDi® rejected the CLABE an active rental pays into.
  case accountAlert
  /// "Te invitan a cobrar".
  case invites
  /// "Invitación enviada a María".
  case sentInvites
  /// "Tu renta".
  case paying
  /// "Otros cobros" the tenant can pay.
  case extras
  /// Cobros: setup steps, or the month's ledger and "Próximas".
  case cobros
  /// Historial's year total and months.
  case history
  case error
}

/// The text tabs at the top of the rental detail: "Pagos" (what is due and what was paid) and "Renta"
/// (the terms, the tenant link and ending the rental).
public enum RentalTab: String, CaseIterable, Sendable {
  case payments
  case rental

  public var title: String {
    switch self {
    case .payments: return "Pagos"
    case .rental: return "Renta"
    }
  }
}

/// What the rental detail's list shows, so the screen can ask which part goes on which tab.
public enum RentalSection: CaseIterable, Sendable {
  /// "Por cobrar" or "Por pagar": the earliest unpaid month.
  case due
  /// "Últimos 12 meses".
  case months
  /// "Otros cobros", with "Nuevo cobro" for the landlord.
  case extras
  /// "Pagos": one row per month.
  case payments
  /// "Detalles", with "Editar renta" and "Editar inquilino".
  case terms
  /// "Enlace para tu inquilino".
  case tenantLink
  /// "Terminar renta", last.
  case end
  case error
}

extension InicioViewModel {
  /// "Este mes" and "Historial" once the landlord has a charge in an earlier month; no tabs
  /// otherwise (someone who only pays, setup, or a first month).
  public var tabs: [InicioTab] { collects && cobros.hasHistory ? InicioTab.allCases : [] }

  /// The tab on screen: the chosen one while the tabs show, "Este mes" (the home as it is) when they
  /// don't, so a chosen "Historial" can't hide the home after the tabs go away.
  public func visibleTab(_ selected: InicioTab) -> InicioTab { tabs.contains(selected) ? selected : .month }

  /// The parts of Inicio on `tab`, in order. "Este mes" is the whole home, including "Tu renta" for
  /// someone who also pays; "Historial" is the history alone.
  public func sections(on selected: InicioTab) -> [InicioSection] {
    var sections: [InicioSection] = []
    if visibleTab(selected) == .history {
      sections.append(.history)
    } else {
      if collects && cobros.accountProblemMessage != nil { sections.append(.accountAlert) }
      if !pendingInvites.isEmpty { sections.append(.invites) }
      if !pendingSentInvites.isEmpty { sections.append(.sentInvites) }
      if pays { sections.append(.paying) }
      if !dueExtras.isEmpty { sections.append(.extras) }
      if collects { sections.append(.cobros) }
    }
    if (errorMessage ?? cobros.errorMessage) != nil { sections.append(.error) }
    return sections
  }

  public func shows(_ section: InicioSection, on selected: InicioTab) -> Bool {
    sections(on: selected).contains(section)
  }

  /// The pinned primary (a setup step, "Nueva renta" or "Pagar") belongs to "Este mes".
  public func showsPrimary(on selected: InicioTab) -> Bool { visibleTab(selected) == .month }
}

extension RentalDetailViewModel {
  /// "Pagos" and "Renta" once the rental has loaded; both always have something (the twelve-month
  /// strip, and the terms).
  public var tabs: [RentalTab] { lease != nil || paidRental != nil ? RentalTab.allCases : [] }

  /// The parts of the detail on `tab`, in order. "Pagos": what is due, the strip, "Otros cobros" and
  /// the months; "Renta": the terms with their edit buttons, the tenant link and "Terminar renta".
  public func sections(on tab: RentalTab) -> [RentalSection] {
    var sections: [RentalSection] = []
    switch tabs.contains(tab) ? tab : .payments {
    case .payments:
      if dueCharge != nil && dueStatus != nil { sections.append(.due) }
      sections.append(.months)
      if showsExtras { sections.append(.extras) }
      if !payments.isEmpty { sections.append(.payments) }
    case .rental:
      sections.append(.terms)
      if !isPaying && tenantLinkLoaded { sections.append(.tenantLink) }
      if canEditLease { sections.append(.end) }
    }
    if errorMessage != nil { sections.append(.error) }
    return sections
  }

  public func shows(_ section: RentalSection, on tab: RentalTab) -> Bool { sections(on: tab).contains(section) }

  /// "Cobrar ahora" or "Pagar", pinned at the bottom of "Pagos" while a month can be paid.
  public func showsPrimary(on tab: RentalTab) -> Bool { shows(.due, on: tab) }
}
