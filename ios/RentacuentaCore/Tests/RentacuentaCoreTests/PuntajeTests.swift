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
      "verifiedNote":"Verificado con CoDi","generatedAt":1763740800000,"generatedDate":"2026-11-21"}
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

@Suite struct NextStepCopyTests {
  private func step(due: String, onTime: Double, tier: String = "Bueno", late: Double = 50) -> ScoreNextStep {
    ScoreNextStep(
      period: MXDate.period(of: due), dueDate: due, amountCentavos: 1_250_000, scoreIfOnTime: onTime, tierIfOnTime: tier,
      scoreIfLate: late, tierIfLate: "En construcción")
  }

  @Test func titles() {
    #expect(step(due: "2026-12-21", onTime: 84.2).title(today: "2026-11-21", currentScore: 83) == "Paga a más tardar el 21 dic para llegar a 84.2.")
    #expect(step(due: "2026-11-21", onTime: 83).title(today: "2026-11-21", currentScore: 79.8) == "Paga hoy para llegar a 83.0.")
    // Inside the grace days the score is for paying today.
    #expect(step(due: "2026-11-20", onTime: 82.9).title(today: "2026-11-21", currentScore: 79.8) == "Paga hoy para llegar a 82.9.")
    #expect(step(due: "2026-12-21", onTime: 100).title(today: "2026-11-21", currentScore: 100) == "Paga a más tardar el 21 dic para mantener 100.0.")
    #expect(step(due: "2026-11-21", onTime: 79.5).title(today: "2026-11-21", currentScore: 79.8) == "Paga hoy para quedar en 79.5.")
  }

  @Test func tierAndLateLines() {
    let ana = step(due: "2026-11-21", onTime: 83, tier: "Excelente", late: 59.1)
    #expect(ana.tierChangeText(currentTier: "Bueno") == "Pasarías a Excelente.")
    #expect(ana.tierChangeText(currentTier: "Excelente") == nil)
    #expect(ana.lateText(currentScore: 79.8) == "Si no pagas a más tardar el 24 nov, bajaría a 59.1.")
    #expect(step(due: "2026-11-21", onTime: 60, late: 40).lateText(currentScore: 30) == "Si no pagas a más tardar el 24 nov, quedaría en 40.0.")
  }

  @Test func firstMonthDueText() {
    #expect(step(due: "2026-12-05", onTime: 52.9).dueText(today: "2026-11-21") == "Tu renta de diciembre vence el 5 dic.")
    #expect(step(due: "2026-11-21", onTime: 52.9).dueText(today: "2026-11-21") == "Tu renta de noviembre vence hoy.")
    #expect(
      step(due: "2026-11-20", onTime: 52.9).dueText(today: "2026-11-21")
        == "Tu renta de noviembre venció el 20 nov. Tienes hasta el 23 nov para pagarla a tiempo.")
  }
}

@Suite struct ScoreChartTests {
  @Test func pointsFromHistory() throws {
    let score = MyScore(
      today: "2026-11-21", hasRentals: true, score: 83, tier: "Excelente", monthsCounted: 2,
      history: [
        ScoreHistoryPoint(period: "2025-12", score: 52.9, tier: "En construcción"),
        ScoreHistoryPoint(period: "2026-01", score: 83, tier: "Excelente"),
      ])
    let points = score.chartPoints
    #expect(points.map(\.period) == ["2025-12", "2026-01"])
    #expect(points.map(\.title) == ["diciembre 2025", "enero 2026"])
    #expect(MXDate.string(from: points[0].date) == "2025-12-01")
    #expect(ScoreFormat.shortMonth(points[1].date) == "ene")
    #expect(ScoreFormat.shortMonth(points[1].date, year: true) == "ene 26")
    #expect(score.showsChart)
    #expect(score.chartSummary == "Tu puntaje subió de 52.9 en diciembre 2025 a 83.0 en enero 2026. El más alto fue 83.0.")
    #expect(score.verifiedText == "Verificado con CoDi · 2 meses contados")

    let one = MyScore(
      today: "2026-11-21", hasRentals: true, score: 52.9, tier: "En construcción",
      history: [ScoreHistoryPoint(period: "2026-10", score: 52.9, tier: "En construcción")])
    #expect(!one.showsChart)
    #expect(ScoreTier.goodMin == 60 && ScoreTier.excellentMin == 80)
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
    #expect(vm.nextStep == nil && vm.firstMonthDueText == nil)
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
    let copy = try #require(vm.nextStep)
    #expect(copy.title == step.title(today: score.today, currentScore: score.score!))
    #expect(copy.late == step.lateText(currentScore: score.score!))
    let preview = try #require(vm.reportPreview(tenantName: "Roberto Nevarez"))
    #expect(!preview.isSample)
    #expect(preview.tenantName == "Roberto Nevarez" && preview.score == score.score)
    #expect(preview.months == score.months && preview.generatedDate == score.today)
    #expect(vm.activeLinks.isEmpty && !vm.hasPastLinks)
  }

  @Test func firstMonthState() {
    let vm = ScoreViewModel(session: makeSession(FakeAPI(seed: .tenant)))
    vm.score = MyScore(
      today: "2026-11-21", hasRentals: true, score: nil, tier: "En construcción",
      nextStep: ScoreNextStep(
        period: "2026-12", dueDate: "2026-12-05", amountCentavos: 900_000, scoreIfOnTime: 52.9,
        tierIfOnTime: "En construcción", scoreIfLate: 0, tierIfLate: "En construcción"))
    #expect(vm.content == .noMonths)
    #expect(vm.firstMonthDueText == "Tu renta de diciembre vence el 5 dic.")
    #expect(vm.nextStep == nil)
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
    try await api.revokeShareLink(token: session.token, shareLinkId: first.shareLinkId)
    #expect(await eventually { vm.activeLinks.count == 1 && vm.hasPastLinks })
  }
}
