import Foundation

/// The tiers of docs/architecture.md section 7: 80 and up is Excelente, 60 to 79.9 is Bueno, and
/// below 60 or under 3 counted months is En construcción.
public enum ScoreTier {
  public static let excellentMin = 80.0
  public static let goodMin = 60.0

  /// One impersonal sentence per tier, the same as the web report's `TIER_TEXT`.
  public static func text(_ tier: String) -> String {
    switch tier {
    case "Excelente": return "80 puntos o más: pagos de renta puntuales y constantes."
    case "Bueno": return "De 60 a 79 puntos: la mayoría de los pagos llegaron a tiempo."
    default: return "El historial todavía es corto (menos de 3 meses) o el puntaje es menor a 60."
    }
  }
}

/// The score as it stood after one counted month, from `score.mine.history`.
public struct ScoreHistoryPoint: Decodable, Sendable, Equatable {
  public let period: String
  public let periodLabel: String
  public let score: Double
  public let tier: String

  public init(period: String, periodLabel: String? = nil, score: Double, tier: String) {
    self.period = period
    self.periodLabel = periodLabel ?? MXDate.monthTitle(period)
    self.score = score
    self.tier = tier
  }

  enum CodingKeys: String, CodingKey { case period, periodLabel, score, tier }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    period = try c.decode(String.self, forKey: .period)
    periodLabel = try c.decodeIfPresent(String.self, forKey: .periodLabel) ?? MXDate.monthTitle(period)
    score = try c.decode(Double.self, forKey: .score)
    tier = try c.decode(String.self, forKey: .tier)
  }
}

/// The next month to pay, from `score.mine.nextStep`: the score if it is paid on time (today, or by
/// its due date) and if it goes unpaid past its grace days (15 days late).
public struct ScoreNextStep: Decodable, Sendable, Equatable {
  public let period: String
  public let periodLabel: String
  public let dueDate: String
  public let graceEndDate: String
  public let amountCentavos: Int
  public let scoreIfOnTime: Double
  public let tierIfOnTime: String
  public let scoreIfLate: Double
  public let tierIfLate: String

  public init(
    period: String, periodLabel: String? = nil, dueDate: String, graceEndDate: String? = nil, amountCentavos: Int,
    scoreIfOnTime: Double, tierIfOnTime: String, scoreIfLate: Double, tierIfLate: String
  ) {
    self.period = period
    self.periodLabel = periodLabel ?? MXDate.monthTitle(period)
    self.dueDate = dueDate
    self.graceEndDate = graceEndDate ?? MXDate.adding(days: 3, to: dueDate)
    self.amountCentavos = amountCentavos
    self.scoreIfOnTime = scoreIfOnTime
    self.tierIfOnTime = tierIfOnTime
    self.scoreIfLate = scoreIfLate
    self.tierIfLate = tierIfLate
  }

  enum CodingKeys: String, CodingKey {
    case period, periodLabel, dueDate, graceEndDate, amountCentavos, scoreIfOnTime, tierIfOnTime, scoreIfLate, tierIfLate
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    period = try c.decode(String.self, forKey: .period)
    periodLabel = try c.decodeIfPresent(String.self, forKey: .periodLabel) ?? MXDate.monthTitle(period)
    dueDate = try c.decode(String.self, forKey: .dueDate)
    graceEndDate = try c.decode(String.self, forKey: .graceEndDate)
    amountCentavos = try c.wireInt(.amountCentavos)
    scoreIfOnTime = try c.decode(Double.self, forKey: .scoreIfOnTime)
    tierIfOnTime = try c.decode(String.self, forKey: .tierIfOnTime)
    scoreIfLate = try c.decode(Double.self, forKey: .scoreIfLate)
    tierIfLate = try c.decode(String.self, forKey: .tierIfLate)
  }

  /// "Paga a más tardar el 21 dic para llegar a 84.2.", "Paga hoy para llegar a 83.0.", or "para
  /// mantener 100.0." when paying on time keeps the score where it is.
  public func title(today: String, currentScore: Double) -> String {
    let when = MXDate.days(from: today, to: dueDate) > 0 ? "Paga a más tardar el \(MXDate.short(dueDate))" : "Paga hoy"
    let target = ScoreFormat.score(scoreIfOnTime)
    let verb: String
    if scoreIfOnTime > currentScore {
      verb = "llegar a"
    } else if scoreIfOnTime == currentScore {
      verb = "mantener"
    } else {
      verb = "quedar en"
    }
    return "\(when) para \(verb) \(target)."
  }

  /// "Pasarías a Excelente." when paying on time changes the tier; nil otherwise.
  public func tierChangeText(currentTier: String) -> String? {
    tierIfOnTime == currentTier ? nil : "Pasarías a \(tierIfOnTime)."
  }

  /// "Si no pagas a más tardar el 24 nov, bajaría a 59.1." An unpaid month counts once its 3 días
  /// de tolerancia end, as 15 days late.
  public func lateText(currentScore: Double) -> String {
    let late = ScoreFormat.score(scoreIfLate)
    let outcome = scoreIfLate < currentScore ? "bajaría a \(late)" : "quedaría en \(late)"
    return "Si no pagas a más tardar el \(MXDate.short(graceEndDate)), \(outcome)."
  }

  /// "Tu renta de diciembre vence el 5 dic.", "… vence hoy." or, inside the grace days, "… venció el
  /// 21 nov. Tienes hasta el 24 nov para pagarla a tiempo."
  public func dueText(today: String) -> String {
    let month = MXDate.monthName(period)
    let days = MXDate.days(from: today, to: dueDate)
    if days > 0 { return "Tu renta de \(month) vence el \(MXDate.short(dueDate))." }
    if days == 0 { return "Tu renta de \(month) vence hoy." }
    return "Tu renta de \(month) venció el \(MXDate.short(dueDate)). Tienes hasta el \(MXDate.short(graceEndDate)) para pagarla a tiempo."
  }
}

/// One point of the "Cómo ha cambiado" chart: the score after a counted month, placed on the 1st of
/// that month.
public struct ScoreChartPoint: Sendable, Equatable, Identifiable {
  public let period: String
  public let date: Date
  /// "noviembre 2026"
  public let title: String
  public let score: Double
  public let tier: String

  public var id: String { period }
}

extension MyScore {
  /// The chart's points, oldest first. A period that is not a valid month is left out.
  public var chartPoints: [ScoreChartPoint] {
    history.compactMap { point in
      guard let date = MXDate.date(from: "\(point.period)-01") else { return nil }
      return ScoreChartPoint(period: point.period, date: date, title: point.periodLabel, score: point.score, tier: point.tier)
    }
  }

  /// A line needs two points.
  public var showsChart: Bool { chartPoints.count >= 2 }

  /// What VoiceOver reads for the chart: "Tu puntaje pasó de 52.9 en noviembre 2025 a 79.8 en
  /// octubre 2026. El más alto fue 79.8."
  public var chartSummary: String {
    let points = chartPoints
    guard let first = points.first, let last = points.last else { return "" }
    let high = points.map(\.score).max() ?? last.score
    let move = last.score > first.score ? "subió" : last.score < first.score ? "bajó" : "se mantuvo"
    return
      "Tu puntaje \(move) de \(ScoreFormat.score(first.score)) en \(first.title) a \(ScoreFormat.score(last.score)) en \(last.title). El más alto fue \(ScoreFormat.score(high))."
  }

  /// "Verificado con CoDi · 13 meses contados", under the score.
  public var verifiedText: String { "Verificado con CoDi · \(monthsText)" }
}

extension ScoreFormat {
  /// "2026-11-01" as a date -> "nov"; with `year`, "nov 26".
  public static func shortMonth(_ date: Date, year: Bool = false) -> String {
    let string = MXDate.string(from: date)
    let month = MXDate.short(string).split(separator: " ").last.map(String.init) ?? ""
    return year ? "\(month) \(string.dropFirst(2).prefix(2))" : month
  }
}

/// A key figure of the lender report ("Meses considerados", "13").
public struct ReportStat: Sendable, Equatable, Identifiable {
  public let label: String
  public let value: String
  public var id: String { label }
}

/// The lender report as `/r/<token>` shows it (`reports.byToken` and `reports.sample`), or a preview
/// of it built on the phone from `score.mine` and the account name. Same fields as the web report.
public struct LenderReport: Decodable, Sendable, Equatable {
  public let tenantName: String
  public let score: Double?
  public let tier: String
  public let monthsCounted: Int
  public let onTimeMonths: Int
  public let streakMonths: Int
  public let totalDaysLate: Int
  public let components: [ScoreComponent]
  public let months: [ScoreMonth]
  public let verifiedNote: String
  public let generatedDate: String
  /// The fixed sample (`reports.sample`), never someone's real history.
  public var isSample: Bool

  public init(
    tenantName: String, score: Double?, tier: String, monthsCounted: Int, onTimeMonths: Int, streakMonths: Int,
    totalDaysLate: Int, components: [ScoreComponent], months: [ScoreMonth], verifiedNote: String = "Verificado con CoDi",
    generatedDate: String, isSample: Bool = false
  ) {
    self.tenantName = tenantName
    self.score = score
    self.tier = tier
    self.monthsCounted = monthsCounted
    self.onTimeMonths = onTimeMonths
    self.streakMonths = streakMonths
    self.totalDaysLate = totalDaysLate
    self.components = components
    self.months = months
    self.verifiedNote = verifiedNote
    self.generatedDate = generatedDate
    self.isSample = isSample
  }

  /// What a bank or a lender would see from a link made now: the same score, components and months.
  public init(preview score: MyScore, tenantName: String) {
    self.init(
      tenantName: tenantName, score: score.score, tier: score.tier, monthsCounted: score.monthsCounted,
      onTimeMonths: score.onTimeMonths, streakMonths: score.streakMonths, totalDaysLate: score.totalDaysLate,
      components: score.components, months: score.months, generatedDate: score.today)
  }

  enum CodingKeys: String, CodingKey {
    case tenantName, score, tier, monthsCounted, onTimeMonths, streakMonths, totalDaysLate, components, months
    case verifiedNote, generatedDate
  }

  /// Decodes `reports.sample`, so `isSample` is true.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    tenantName = try c.decode(String.self, forKey: .tenantName)
    score = try c.decodeIfPresent(Double.self, forKey: .score)
    tier = try c.decode(String.self, forKey: .tier)
    monthsCounted = try c.wireIntIfPresent(.monthsCounted) ?? 0
    onTimeMonths = try c.wireIntIfPresent(.onTimeMonths) ?? 0
    streakMonths = try c.wireIntIfPresent(.streakMonths) ?? 0
    totalDaysLate = try c.wireIntIfPresent(.totalDaysLate) ?? 0
    components = try c.decodeIfPresent([ScoreComponent].self, forKey: .components) ?? []
    months = try c.decodeIfPresent([ScoreMonth].self, forKey: .months) ?? []
    verifiedNote = try c.decodeIfPresent(String.self, forKey: .verifiedNote) ?? "Verificado con CoDi"
    generatedDate = try c.decode(String.self, forKey: .generatedDate)
    isSample = true
  }

  /// "83.0", or "Sin puntaje" while no month counts.
  public var scoreText: String { score.map(ScoreFormat.score) ?? "Sin puntaje" }

  public var tierText: String { ScoreTier.text(tier) }

  public var stats: [ReportStat] {
    [
      ReportStat(label: "Meses considerados", value: "\(monthsCounted)"),
      ReportStat(label: "Pagados a tiempo", value: "\(onTimeMonths) de \(monthsCounted)"),
      ReportStat(label: "Racha actual", value: streakMonths == 1 ? "1 mes" : "\(streakMonths) meses"),
      ReportStat(label: "Días de atraso en total", value: "\(totalDaysLate)"),
    ]
  }

  /// "Periodo: nov 2025 – nov 2026", from the oldest to the newest month listed.
  public var periodText: String? {
    let periods = months.map(\.period).sorted()
    guard let first = periods.first, let last = periods.last else { return nil }
    let a = Self.shortPeriod(first), b = Self.shortPeriod(last)
    return a == b ? "Periodo: \(a)" : "Periodo: \(a) – \(b)"
  }

  /// "Generado el 21 de noviembre de 2026 con rentacuenta."
  public var generatedText: String { "Generado el \(MXDate.long(generatedDate)) con rentacuenta." }

  /// "2026-11" -> "nov 2026"
  static func shortPeriod(_ period: String) -> String {
    let month = MXDate.short("\(period)-01").split(separator: " ").last.map(String.init) ?? ""
    return "\(month) \(period.prefix(4))"
  }
}

extension ScoreMonth {
  /// The month's result on the lender report: "A tiempo", "Con atraso" or "Sin pagar".
  public var reportResult: (label: String, tone: BadgeTone) {
    if !paid { return ("Sin pagar", .danger) }
    return onTime ? ("A tiempo", .success) : ("Con atraso", .warning)
  }

  /// "Vencía el 1 nov · Pagó el 5 nov (4 días después)", or "Vencía el 1 nov" when unpaid.
  public var reportDetail: String {
    let due = "Vencía el \(MXDate.short(dueDate))"
    guard let paidDate else { return due }
    let late = daysLate > 0 ? " (\(daysLate == 1 ? "1 día" : "\(daysLate) días") después)" : ""
    return "\(due) · Pagó el \(MXDate.short(paidDate))\(late)"
  }
}

/// One way the score is made, for the explainer before someone has a score of their own.
public struct ScoreExplainerRow: Sendable, Equatable, Identifiable {
  public let key: String
  public let label: String
  public let detail: String
  /// "hasta 40"
  public let maxText: String
  public var id: String { key }
}

public enum ScoreExplainer {
  /// The four components in the order of `ScoreComponent`, with their maximum points.
  public static let rows: [ScoreExplainerRow] = [
    ScoreExplainerRow(
      key: "onTime", label: "Pagos a tiempo", detail: "A más tardar 3 días después de la fecha de pago.",
      maxText: "hasta 40"),
    ScoreExplainerRow(key: "history", label: "Historial", detail: "Los meses que llevas; cuentan hasta 24.", maxText: "hasta 30"),
    ScoreExplainerRow(key: "streak", label: "Racha actual", detail: "Meses seguidos a tiempo; cuentan hasta 12.", maxText: "hasta 20"),
    ScoreExplainerRow(
      key: "avgLate", label: "Días de atraso", detail: "Con 0 días en promedio son 10 puntos; con 15 o más, 0.",
      maxText: "hasta 10"),
  ]

  /// The tiers in one line, under the components.
  public static let tiersText =
    "80 o más es Excelente y de 60 a 79 es Bueno. Con menos de 60, o menos de 3 meses, está En construcción. Solo cuentan los pagos con CoDi."
}
