import Foundation
import Testing

@testable import RentacuentaCore

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
  try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

/// Ana on the demo day 2026-11-21: November 2025 paid 4 days late, December to October on the due
/// date (the 21st), November due today.
private enum Ana {
  static let today = "2026-11-21"

  static func charge(_ period: String, paidAfter: Int?, dueDay: Int = 21, lease: String = "l1") -> FakeAPI.Charge {
    let due = MXDate.dueDate(period: period, dueDay: dueDay)
    return FakeAPI.Charge(
      id: "\(lease)_\(period)", leaseId: lease, landlordId: "u", period: period, dueDate: due, amountCentavos: 1_250_000,
      status: paidAfter == nil ? .scheduled : .paid, paidDate: paidAfter.map { MXDate.adding(days: $0, to: due) },
      paidVia: paidAfter == nil ? nil : "codi")
  }

  static var history: [FakeAPI.Charge] {
    (0..<12).map { i in charge(MXDate.addingMonths(i - 12, to: "2026-11"), paidAfter: i == 0 ? 4 : 0) }
  }

  static func lease(_ id: String = "l1", dueDay: Int = 21, status: String = "active", endDate: String? = nil) -> FakeAPI.Lease {
    FakeAPI.Lease(
      id: id, landlordId: "u", unitId: "x", tenantId: "t", bankAccountId: "b", rentCentavos: 1_250_000, dueDay: dueDay,
      startDate: "2025-10-01", endDate: endDate, status: status)
  }
}

@Suite struct PuntajeDecodingTests {
  @Test func scoreMineWithHistoryAndNextStep() throws {
    let score = try decode(
      MyScore.self,
      #"""
      {"today":"2026-11-21","hasRentals":true,"score":79.8,"tier":"Bueno","monthsCounted":12,"onTimeMonths":11,
      "streakMonths":11,"totalDaysLate":4,"components":[],"months":[],
      "history":[{"period":"2025-11","periodLabel":"noviembre 2025","score":52.9,"tier":"En construcción"},
      {"period":"2026-10","periodLabel":"octubre 2026","score":79.8,"tier":"Bueno"}],
      "nextStep":{"period":"2026-11","periodLabel":"noviembre 2026","dueDate":"2026-11-21","graceEndDate":"2026-11-24",
      "amountCentavos":1250000.0,"scoreIfOnTime":83,"tierIfOnTime":"Excelente","scoreIfLate":59.1,"tierIfLate":"En construcción"}}
      """#)
    #expect(score.history.map(\.score) == [52.9, 79.8])
    #expect(score.history.last?.periodLabel == "octubre 2026")
    let step = try #require(score.nextStep)
    #expect(step.amountCentavos == 1_250_000)
    #expect(step.graceEndDate == "2026-11-24")
    #expect(step.scoreIfOnTime == 83 && step.tierIfOnTime == "Excelente")
    #expect(step.scoreIfLate == 59.1)

    let none = try decode(
      MyScore.self,
      #"{"today":"2026-11-21","hasRentals":false,"score":null,"tier":"En construcción","components":[],"months":[],"history":[],"nextStep":null}"#
    )
    #expect(none.history.isEmpty && none.nextStep == nil)
    // A backend from before these fields still decodes.
    let older = try decode(MyScore.self, #"{"today":"2026-11-21","hasRentals":true,"score":null,"tier":"En construcción"}"#)
    #expect(older.history.isEmpty && older.nextStep == nil)
  }

  @Test func sampleReport() throws {
    let report = try decode(
      LenderReport.self,
      #"""
      {"status":"ok","tenantName":"Ana López","score":83,"tier":"Excelente","monthsCounted":13,"onTimeMonths":12,
      "streakMonths":12,"totalDaysLate":4,"components":[],"months":[
      {"period":"2026-11","periodLabel":"noviembre 2026","dueDate":"2026-11-01","paidDate":"2026-11-01","paid":true,"onTime":true,"daysLate":0,"amountCentavos":1250000},
      {"period":"2025-11","periodLabel":"noviembre 2025","dueDate":"2025-11-01","paidDate":"2025-11-05","paid":true,"onTime":false,"daysLate":4,"amountCentavos":1250000}],
      "verifiedNote":"Verificado con CoDi®","generatedAt":1763740800000,"generatedDate":"2026-11-21"}
      """#)
    #expect(report.isSample)
    #expect(report.scoreText == "83.0")
    #expect(report.tierText == "80 puntos o más: pagos de renta puntuales y constantes.")
    #expect(report.periodText == "Periodo: nov 2025 – nov 2026")
    #expect(report.generatedText == "Generado el 21 de noviembre de 2026 con rentacuenta.")
    #expect(report.stats.map(\.value) == ["13", "12 de 13", "12 meses", "4"])
    #expect(report.months[1].reportResult.label == "Con atraso")
    #expect(report.months[1].reportDetail == "Vencía el 1 nov · Pagó el 5 nov (4 días después)")
  }

  @Test func convexFunctionName() async throws {
    #expect(ConvexFunction.reportsSample == "reports:sample")
  }
}

@Suite struct NextStepLineTests {
  private func step(due: String, onTime: Double, tier: String = "Bueno", late: Double = 50) -> ScoreNextStep {
    ScoreNextStep(
      period: MXDate.period(of: due), dueDate: due, amountCentavos: 1_250_000, scoreIfOnTime: onTime, tierIfOnTime: tier,
      scoreIfLate: late, tierIfLate: "En construcción")
  }

  @Test func risesStaysDrops() {
    let today = "2026-11-21"
    #expect(step(due: "2026-12-21", onTime: 84.2, tier: "Excelente").line(today: today, currentScore: 83, currentTier: "Excelente") == "Paga a más tardar el 21 dic y llegas a 84.2")
    #expect(step(due: "2026-11-21", onTime: 79.9).line(today: today, currentScore: 79.8, currentTier: "Bueno") == "Paga hoy y llegas a 79.9")
    // Inside the grace days the score is for paying today.
    #expect(step(due: "2026-11-20", onTime: 79.9).line(today: today, currentScore: 79.8, currentTier: "Bueno") == "Paga hoy y llegas a 79.9")
    #expect(step(due: "2026-12-21", onTime: 100, tier: "Excelente").line(today: today, currentScore: 100, currentTier: "Excelente") == "Paga a más tardar el 21 dic y te mantienes en 100.0")
    #expect(step(due: "2026-11-21", onTime: 79.5).line(today: today, currentScore: 79.8, currentTier: "Bueno") == "Paga hoy y quedas en 79.5")
  }

  @Test func tierChangeIsFoldedIn() {
    let ana = step(due: "2026-11-21", onTime: 83, tier: "Excelente", late: 59.1)
    #expect(ana.line(today: "2026-11-21", currentScore: 79.8, currentTier: "Bueno") == "Paga hoy y llegas a 83.0, Excelente")
    #expect(!ana.line(today: "2026-11-21", currentScore: 79.8, currentTier: "Bueno").contains("59.1"))
    #expect(
      step(due: "2026-12-05", onTime: 61, tier: "Bueno").line(today: "2026-11-21", currentScore: 58, currentTier: "En construcción")
        == "Paga a más tardar el 5 dic y llegas a 61.0, Bueno")
  }

  @Test func beforeTheFirstCountedMonth() {
    let first = step(due: "2026-12-05", onTime: 52.9, tier: "En construcción")
    #expect(first.line(today: "2026-11-21", currentScore: nil, currentTier: "En construcción") == "Paga a más tardar el 5 dic y empiezas con 52.9")
    #expect(step(due: "2026-11-21", onTime: 52.9).line(today: "2026-11-21", currentScore: nil, currentTier: "En construcción") == "Paga hoy y empiezas con 52.9")
  }
}

@Suite struct ScoreProgressTests {
  @Test func fractionsAcrossTheTiers() {
    let cases: [(Double, Double)] = [(0, 0), (59.9, 59.9 / 60), (60, 0), (79.8, 19.8 / 20), (80, 0), (100, 1)]
    for (score, fraction) in cases {
      let progress = ScoreProgress(score: score, monthsCounted: 12)
      #expect(abs(progress.fraction - fraction) < 0.0001, "score \(score)")
    }
  }

  @Test func gapText() {
    #expect(ScoreProgress(score: 0, monthsCounted: 5).text == "A 60.0 de Bueno")
    #expect(ScoreProgress(score: 59.9, monthsCounted: 5).text == "A 0.1 de Bueno")
    #expect(ScoreProgress(score: 60, monthsCounted: 5).text == "A 20.0 de Excelente")
    #expect(ScoreProgress(score: 76.8, monthsCounted: 12).text == "A 3.2 de Excelente")
    #expect(ScoreProgress(score: 79.8, monthsCounted: 12).text == "A 0.2 de Excelente")
  }

  @Test func excelente() {
    let top = ScoreProgress(score: 83, monthsCounted: 13)
    #expect(top.text == "El nivel más alto · sigue pagando a tiempo")
    #expect(abs(top.fraction - 0.15) < 0.0001)
    #expect(ScoreProgress(score: 80, monthsCounted: 3).text == top.text)
  }

  @Test func enConstruccionUnderThreeMonths() {
    // A high score with fewer than 3 months still has no tier: the bar counts months.
    let two = ScoreProgress(score: 72.5, monthsCounted: 2)
    #expect(two.text == "Falta 1 mes para tu primer nivel")
    #expect(abs(two.fraction - 2.0 / 3) < 0.0001)
    #expect(ScoreProgress(score: 52.9, monthsCounted: 1).text == "Faltan 2 meses para tu primer nivel")
    let none = ScoreProgress(score: nil, monthsCounted: 0)
    #expect(none.text == "Faltan 3 meses para tu primer nivel" && none.fraction == 0)
    #expect(ScoreProgress(score: 55, monthsCounted: 3).text == "A 5.0 de Bueno")
  }

  @Test func componentFraction() {
    let c = ScoreComponent(key: "onTime", label: "Pagos a tiempo", points: 32, maxPoints: 40, explanation: "")
    #expect(c.fraction == 0.8 && c.pointsText == "32 de 40")
    #expect(ScoreComponent(key: "x", label: "", points: 1, maxPoints: 0, explanation: "").fraction == 0)
  }
}

@Suite struct ScoreChartTests {
  private func history(_ scores: [Double]) -> [ScoreHistoryPoint] {
    scores.enumerated().map { i, score in
      ScoreHistoryPoint(period: MXDate.addingMonths(i, to: "2025-12"), score: score, tier: score >= 60 ? "Bueno" : "En construcción")
    }
  }

  @Test func startsAtTheThirdCountedMonth() throws {
    let score = MyScore(
      today: "2026-11-21", hasRentals: true, score: 83, tier: "Excelente", monthsCounted: 4,
      history: history([8.6, 32.8, 52.9, 83]))
    let points = score.chartPoints
    #expect(points.map(\.period) == ["2026-02", "2026-03"])
    #expect(points.map(\.title) == ["febrero 2026", "marzo 2026"])
    #expect(MXDate.string(from: points[0].date) == "2026-02-01")
    #expect(ScoreFormat.shortMonth(points[1].date) == "mar")
    #expect(ScoreFormat.shortMonth(points[1].date, year: true) == "mar 26")
    #expect(score.showsChart)
    #expect(score.chartSummary == "Tu puntaje subió de 52.9 en febrero 2026 a 83.0 en marzo 2026. El más alto fue 83.0.")
    #expect(score.verifiedText == "Verificado con CoDi® · 4 meses")
  }

  @Test func needsTwoPointsFromTheThirdMonth() {
    for count in 0...3 {
      let score = MyScore(
        today: "2026-11-21", hasRentals: true, score: 50, tier: "En construcción", monthsCounted: count,
        history: history(Array(repeating: 50, count: count)))
      #expect(!score.showsChart, "\(count) months")
    }
    let one = MyScore(today: "2026-11-21", hasRentals: true, score: 52.9, tier: "En construcción", monthsCounted: 1)
    #expect(one.verifiedText == "Verificado con CoDi® · 1 mes")
    #expect(ScoreTier.goodMin == 60 && ScoreTier.excellentMin == 80)
  }

  @Test func scaleFitsTheData() {
    #expect(ScoreChartScale.domain([42.9, 79.8]) == 33...90)
    // A flat line still gets room above and below; the range stays inside 0...100.
    #expect(ScoreChartScale.domain([100, 100]) == 98...100)
    #expect(ScoreChartScale.domain([1, 2]) == 0...4)
    #expect(ScoreChartScale.domain([]) == 0...100)
  }

  @Test func aboutFourMonthLabels() throws {
    let dates = (0..<10).compactMap { MXDate.date(from: "\(MXDate.addingMonths($0, to: "2026-01"))-01") }
    #expect(ScoreChartScale.axisDates(dates) == [dates[0], dates[3], dates[6], dates[9]])
    #expect(ScoreChartScale.axisDates(Array(dates.prefix(3))) == Array(dates.prefix(3)))
    #expect(ScoreChartScale.axisDates(Array(dates.prefix(5))) == [dates[0], dates[2], dates[4]])
  }
}

@Suite struct FakeScoreDetailsTests {
  @Test func historyEndsAtTheScore() {
    let charges = Ana.history + [Ana.charge("2026-11", paidAfter: nil)]
    let history = FakeAPI.scoreHistory(charges, today: Ana.today)
    #expect(history.count == 12)
    #expect(history.last?.score == 79.8)
    #expect(history.last?.score == FakeAPI.computeScore(charges, today: Ana.today, hasRentals: true).score)
    #expect(history.first?.score == FakeAPI.computeScore([Ana.history[0]], today: Ana.today, hasRentals: true).score)
  }

  @Test func nextStepIsTheMonthDueToday() throws {
    let due = Ana.charge("2026-11", paidAfter: nil)
    let next = try #require(FakeAPI.nextCharge([(Ana.lease(), Ana.history + [due])], today: Ana.today))
    #expect(next.replaces == due.id)
    let step = FakeAPI.nextStep(others: Ana.history, next: next.charge, today: Ana.today)
    #expect(step.scoreIfOnTime == 83 && step.tierIfOnTime == "Excelente")
    #expect(step.scoreIfLate == 59.1)
    #expect(
      step.scoreIfOnTime
        == FakeAPI.computeScore(Ana.history + [Ana.charge("2026-11", paidAfter: 0)], today: Ana.today, hasRentals: true).score)
  }

  @Test func nextMonthAfterPayingAndSoonestAcrossRentals() throws {
    let paid = Ana.history + [Ana.charge("2026-11", paidAfter: 0)]
    let next = try #require(FakeAPI.nextCharge([(Ana.lease(), paid)], today: Ana.today))
    #expect(next.replaces == nil)
    #expect(next.charge.dueDate == "2026-12-21")

    let other = Ana.charge("2026-11", paidAfter: nil, dueDay: 23, lease: "l2")
    let both = try #require(
      FakeAPI.nextCharge([(Ana.lease(), paid), (Ana.lease("l2", dueDay: 23), [other])], today: Ana.today))
    #expect(both.replaces == other.id)

    let ended = Ana.lease(status: "ended", endDate: "2026-11-30")
    #expect(FakeAPI.nextCharge([(ended, paid)], today: Ana.today) == nil)
    #expect(FakeAPI.nextCharge([], today: Ana.today) == nil)
  }

  @Test func sampleIsAnaAt83() {
    let sample = FakeAPI.sampleReport(today: Ana.today)
    #expect(sample.isSample && sample.tenantName == "Ana López")
    #expect(sample.scoreText == "83.0" && sample.tier == "Excelente" && sample.monthsCounted == 13)
  }
}

@MainActor
@Suite struct PuntajeViewModelTests {
  @Test func noRentalsShowsTheSample() async {
    let vm = ScoreViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .noRentals && vm.sample != nil })
    #expect(vm.sample?.scoreText == "83.0")
    #expect(vm.nextStepLine == nil && vm.progress == nil)
    #expect(vm.sampleProgress?.text == "El nivel más alto · sigue pagando a tiempo")
    #expect(vm.reportPreview(tenantName: "Roberto") == nil)
    #expect(!vm.canShare)
  }

  @Test func scoreStateHasHistoryNextStepAndPreview() async throws {
    let vm = ScoreViewModel(session: makeSession(FakeAPI(seed: .tenant)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .score })
    let score = try #require(vm.score)
    #expect(score.history.last?.score == score.score)
    #expect(score.history.count == score.monthsCounted)
    let step = try #require(score.nextStep)
    #expect(vm.nextStepLine == step.line(today: score.today, currentScore: score.score, currentTier: score.tier))
    #expect(vm.progress == ScoreProgress(score: score.score, monthsCounted: score.monthsCounted))
    let preview = try #require(vm.reportPreview(tenantName: "Roberto Nevarez"))
    #expect(!preview.isSample)
    #expect(preview.tenantName == "Roberto Nevarez" && preview.score == score.score)
    #expect(preview.months == score.months && preview.generatedDate == score.today)
    #expect(vm.activeLinks.isEmpty && !vm.showsLinksRow && vm.linksValue == nil)
  }

  @Test func firstMonthState() {
    let vm = ScoreViewModel(session: makeSession(FakeAPI(seed: .tenant)))
    vm.score = MyScore(
      today: "2026-11-21", hasRentals: true, score: nil, tier: "En construcción",
      nextStep: ScoreNextStep(
        period: "2026-12", dueDate: "2026-12-05", amountCentavos: 900_000, scoreIfOnTime: 52.9,
        tierIfOnTime: "En construcción", scoreIfLate: 0, tierIfLate: "En construcción"))
    #expect(vm.content == .noMonths)
    #expect(vm.nextStepLine == "Paga a más tardar el 5 dic y empiezas con 52.9")
    #expect(vm.progress?.text == "Faltan 3 meses para tu primer nivel")
    #expect(vm.progress?.fraction == 0)
  }

  @Test func linksOnThePage() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let vm = ScoreViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .score })
    let first = try await api.createShareLink(token: session.token, label: "Banco")
    _ = try await api.createShareLink(token: session.token, label: nil)
    #expect(await eventually { vm.activeLinks.count == 2 })
    #expect(vm.showsLinksRow && vm.linksValue == "2 activos")
    try await api.revokeShareLink(token: session.token, shareLinkId: first.shareLinkId)
    #expect(await eventually { vm.activeLinks.count == 1 })
    #expect(vm.linksValue == "1 activo")
    _ = try await api.revokeShareLink(token: session.token, shareLinkId: (vm.activeLinks.first?.id)!)
    #expect(await eventually { vm.activeLinks.isEmpty })
    // Links that ended keep the row, without a count.
    #expect(vm.showsLinksRow && vm.linksValue == nil)
  }
}
