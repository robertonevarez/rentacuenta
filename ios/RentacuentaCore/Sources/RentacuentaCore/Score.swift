import Foundation

/// A score component, from `score.mine` and the lender report. Always four, in this order:
/// "Pagos a tiempo" (40), "Historial" (30), "Racha actual" (20), "Días de atraso" (10).
public struct ScoreComponent: Decodable, Sendable, Equatable, Identifiable {
  public let key: String
  public let label: String
  public let points: Double
  public let maxPoints: Double
  /// One impersonal sentence from the backend ("11 de 12 meses pagados a tiempo, …").
  public let explanation: String

  public var id: String { key }

  public init(key: String, label: String, points: Double, maxPoints: Double, explanation: String) {
    self.key = key
    self.label = label
    self.points = points
    self.maxPoints = maxPoints
    self.explanation = explanation
  }

  /// "36.9 de 40"
  public var pointsText: String { "\(ScoreFormat.points(points)) de \(ScoreFormat.points(maxPoints))" }

  /// How full the component's bar is, 0...1.
  public var fraction: Double { maxPoints > 0 ? min(1, max(0, points / maxPoints)) : 0 }
}

/// A month that counts toward the score, newest due date first. Declared months never appear.
public struct ScoreMonth: Decodable, Sendable, Equatable {
  public let period: String
  public let periodLabel: String
  public let dueDate: String
  public let paidDate: String?
  public let paid: Bool
  public let onTime: Bool
  /// 0-15; an unpaid counted month is 15.
  public let daysLate: Int
  public let amountCentavos: Int

  public init(
    period: String, periodLabel: String? = nil, dueDate: String, paidDate: String? = nil, paid: Bool, onTime: Bool,
    daysLate: Int, amountCentavos: Int
  ) {
    self.period = period
    self.periodLabel = periodLabel ?? MXDate.monthTitle(period)
    self.dueDate = dueDate
    self.paidDate = paidDate
    self.paid = paid
    self.onTime = onTime
    self.daysLate = daysLate
    self.amountCentavos = amountCentavos
  }

  enum CodingKeys: String, CodingKey { case period, periodLabel, dueDate, paidDate, paid, onTime, daysLate, amountCentavos }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    period = try c.decode(String.self, forKey: .period)
    periodLabel = try c.decodeIfPresent(String.self, forKey: .periodLabel) ?? MXDate.monthTitle(period)
    dueDate = try c.decode(String.self, forKey: .dueDate)
    paidDate = try c.decodeIfPresent(String.self, forKey: .paidDate)
    paid = try c.decode(Bool.self, forKey: .paid)
    onTime = try c.decode(Bool.self, forKey: .onTime)
    daysLate = try c.wireInt(.daysLate)
    amountCentavos = try c.wireInt(.amountCentavos)
  }

  /// "Noviembre 2026"
  public var title: String { periodLabel.prefix(1).uppercased(with: Money.locale) + periodLabel.dropFirst() }

  /// "Pagado el 1 nov · a tiempo", "Pagado el 9 nov · 4 días tarde", "Sin pagar · cuenta como 15 días tarde".
  public var statusText: String {
    guard paid else { return "Sin pagar · cuenta como \(daysLate) días tarde" }
    let when = paidDate.map { "Pagado el \(MXDate.short($0))" } ?? "Pagado"
    if onTime { return "\(when) · a tiempo" }
    return "\(when) · \(daysLate == 1 ? "1 día tarde" : "\(daysLate) días tarde")"
  }
}

/// The signed-in person's rent score, from `score.mine`. It spans every rental they pay, with every
/// landlord, active or ended.
public struct MyScore: Decodable, Sendable, Equatable {
  public let today: String
  /// False when no landlord has added this person as a tenant yet.
  public let hasRentals: Bool
  /// Nil while no month counts yet.
  public let score: Double?
  /// "Excelente", "Bueno" or "En construcción".
  public let tier: String
  public let monthsCounted: Int
  public let onTimeMonths: Int
  public let streakMonths: Int
  public let totalDaysLate: Int
  public let components: [ScoreComponent]
  public let months: [ScoreMonth]
  /// The score after each counted month, oldest first; the last point is `score`.
  public let history: [ScoreHistoryPoint]
  /// The next month to pay and what paying it on time, or late, makes the score. Nil with no month coming.
  public let nextStep: ScoreNextStep?

  public init(
    today: String, hasRentals: Bool, score: Double?, tier: String, monthsCounted: Int = 0, onTimeMonths: Int = 0,
    streakMonths: Int = 0, totalDaysLate: Int = 0, components: [ScoreComponent] = [], months: [ScoreMonth] = [],
    history: [ScoreHistoryPoint] = [], nextStep: ScoreNextStep? = nil
  ) {
    self.today = today
    self.hasRentals = hasRentals
    self.score = score
    self.tier = tier
    self.monthsCounted = monthsCounted
    self.onTimeMonths = onTimeMonths
    self.streakMonths = streakMonths
    self.totalDaysLate = totalDaysLate
    self.components = components
    self.months = months
    self.history = history
    self.nextStep = nextStep
  }

  enum CodingKeys: String, CodingKey {
    case today, hasRentals, score, tier, monthsCounted, onTimeMonths, streakMonths, totalDaysLate, components, months
    case history, nextStep
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    today = try c.decode(String.self, forKey: .today)
    hasRentals = try c.decode(Bool.self, forKey: .hasRentals)
    score = try c.decodeIfPresent(Double.self, forKey: .score)
    tier = try c.decode(String.self, forKey: .tier)
    monthsCounted = try c.wireIntIfPresent(.monthsCounted) ?? 0
    onTimeMonths = try c.wireIntIfPresent(.onTimeMonths) ?? 0
    streakMonths = try c.wireIntIfPresent(.streakMonths) ?? 0
    totalDaysLate = try c.wireIntIfPresent(.totalDaysLate) ?? 0
    components = try c.decodeIfPresent([ScoreComponent].self, forKey: .components) ?? []
    months = try c.decodeIfPresent([ScoreMonth].self, forKey: .months) ?? []
    history = try c.decodeIfPresent([ScoreHistoryPoint].self, forKey: .history) ?? []
    nextStep = try c.decodeIfPresent(ScoreNextStep.self, forKey: .nextStep)
  }

  /// "79.8", always with one decimal like the lender report; nil while no month counts.
  public var scoreText: String? { score.map(ScoreFormat.score) }

  /// "10 meses contados"
  public var monthsText: String { monthsCounted == 1 ? "1 mes contado" : "\(monthsCounted) meses contados" }
}

public enum ScoreFormat {
  /// 79.8 -> "79.8", 83 -> "83.0"
  public static func score(_ value: Double) -> String { String(format: "%.1f", value) }

  /// 36.9 -> "36.9", 40 -> "40"
  public static func points(_ value: Double) -> String {
    let tenths = (value * 10).rounded()
    return tenths.truncatingRemainder(dividingBy: 10) == 0 ? String(Int(tenths / 10)) : String(format: "%.1f", tenths / 10)
  }
}
