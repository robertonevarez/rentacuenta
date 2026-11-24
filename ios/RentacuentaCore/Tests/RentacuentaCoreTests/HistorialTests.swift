import Foundation
import Testing

@testable import RentacuentaCore

@MainActor
@Suite struct HistorialTests {
  private func month(_ period: String, paid: Int, of count: Int, late: Int = 0, collected: Int = 0, due: Int = 0)
    -> HistoryMonth
  {
    HistoryMonth(
      period: period, collectedCentavos: collected, dueCentavos: due, chargeCount: count, paidCount: paid,
      lateCount: late)
  }

  @Test func detailLineCountsPaidAndLate() {
    let full = HistorialViewModel.detail(for: month("2026-10", paid: 3, of: 3))
    #expect(full == CobrosViewModel.RowDetail(text: "3 de 3 pagadas", isLate: false))
    let late = HistorialViewModel.detail(for: month("2026-10", paid: 2, of: 3, late: 1))
    #expect(late == CobrosViewModel.RowDetail(text: "2 de 3 pagadas · 1 atrasada", isLate: true))
    #expect(HistorialViewModel.detail(for: month("2026-10", paid: 0, of: 2, late: 2)).text == "0 de 2 pagadas · 2 atrasadas")
    #expect(HistorialViewModel.detail(for: month("2026-10", paid: 1, of: 1)).text == "1 de 1 pagada")
    // Not late yet (this month, or an ended rental's month): only the paid count.
    #expect(HistorialViewModel.detail(for: month("2026-11", paid: 1, of: 3)) == .init(text: "1 de 3 pagadas", isLate: false))
    #expect(HistorialViewModel.isSettled(month("2026-10", paid: 3, of: 3)))
    #expect(!HistorialViewModel.isSettled(month("2026-10", paid: 2, of: 3)))
    #expect(HistorialViewModel.title(of: month("2026-10", paid: 0, of: 1)) == "Octubre 2026")
  }

  @Test func oneYearHasNoLabelAndMonthsAreNewestFirst() {
    let sections = HistorialViewModel.sections(of: [
      month("2026-09", paid: 1, of: 1), month("2026-11", paid: 0, of: 1), month("2026-10", paid: 1, of: 1),
    ])
    #expect(sections.count == 1)
    #expect(sections[0].label == nil)
    #expect(sections[0].months.map(\.period) == ["2026-11", "2026-10", "2026-09"])
  }

  @Test func historyAcrossYearsIsGroupedByYearWithLabels() {
    let sections = HistorialViewModel.sections(of: [
      month("2025-12", paid: 1, of: 1), month("2026-01", paid: 1, of: 1), month("2025-11", paid: 1, of: 1),
    ])
    #expect(sections.map(\.label) == ["2026", "2025"])
    #expect(sections.map { $0.months.map(\.period) } == [["2026-01"], ["2025-12", "2025-11"]])
  }

  @Test func yearTotalIsTheCurrentYearsEvenWhenHistorySpansMore() {
    let vm = HistorialViewModel(session: makeSession(FakeAPI()))
    vm.history = ChargeHistory(
      today: "2026-01-20", period: "2026-01",
      months: [
        month("2026-01", paid: 1, of: 2, collected: 500_000, due: 1_000_000),
        month("2025-12", paid: 2, of: 2, collected: 1_000_000, due: 1_000_000),
        month("2025-11", paid: 1, of: 1, collected: 500_000, due: 500_000),
      ])
    #expect(vm.yearTitle == "Cobrado en 2026")
    #expect(vm.yearTotal == HistoryYear(year: "2026", collectedCentavos: 500_000, dueCentavos: 1_000_000))
    #expect(vm.history?.years.last == HistoryYear(year: "2025", collectedCentavos: 1_500_000, dueCentavos: 1_500_000))
    #expect(vm.sections.map(\.label) == ["2026", "2025"])

    // A new year before its first charge: nothing collected yet this year.
    vm.history = ChargeHistory(
      today: "2027-01-02", period: "2027-01", months: [month("2026-12", paid: 1, of: 1, collected: 9, due: 9)])
    #expect(vm.yearTitle == "Cobrado en 2027")
    #expect(vm.yearTotal == HistoryYear(year: "2027", collectedCentavos: 0, dueCentavos: 0))
  }

  @Test func decodesTheBackendsHistory() throws {
    let json = #"""
      {"today":"2026-11-17","period":"2026-11","months":[{"period":"2026-11","collectedCentavos":0,"dueCentavos":1250000.0,
      "chargeCount":1,"paidCount":0,"lateCount":0}],"years":[{"year":"2026","collectedCentavos":0,"dueCentavos":1250000}]}
      """#
    let history = try JSONDecoder().decode(ChargeHistory.self, from: Data(json.utf8))
    #expect(history.months == [month("2026-11", paid: 0, of: 1, due: 1_250_000)])
    #expect(history.years == [HistoryYear(year: "2026", collectedCentavos: 0, dueCentavos: 1_250_000)])
    let page = try JSONDecoder().decode(
      ChargesPage.self, from: Data(#"{"today":"2026-11-17","period":"2026-11","rows":[],"overdue":[],"hasHistory":true}"#.utf8))
    #expect(page.hasHistory)
  }

  @Test func monthLedgerOfAPastMonthSaysSinPagarAndSkipsEarlierMonths() {
    let late = ChargeRow(
      id: "c1", leaseId: "l1", unitLabel: "Depto 5", tenantName: "Luis", period: "2026-10", dueDate: "2026-10-10",
      amountCentavos: 980_000, status: .late)
    let paid = ChargeRow(
      id: "c2", leaseId: "l2", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-10", dueDate: "2026-10-20",
      amountCentavos: 1_250_000, status: .paid, paidVia: "codi", paidDate: "2026-10-20")
    let earlier = ChargeRow(
      id: "c0", leaseId: "l1", unitLabel: "Depto 5", tenantName: "Luis", period: "2026-09", dueDate: "2026-09-10",
      amountCentavos: 980_000, status: .late)
    let page = ChargesPage(today: "2026-11-20", period: "2026-10", rows: [late, paid], overdue: [earlier])
    let ledger = MonthLedger(page: page, includesOverdue: false)
    #expect(ledger.isPast)
    #expect(ledger.dueTitle == "Sin pagar")
    #expect(ledger.dueRows.map(\.id) == ["c1"])
    #expect(ledger.paidRows.map(\.id) == ["c2"])
    #expect(ledger.segments == [true, false])
    #expect(ledger.paidCentavos == 1_250_000 && ledger.totalCentavos == 2_230_000)
    #expect(ledger.title == "Octubre 2026")
    // The month is the screen's title, so rows don't repeat it.
    #expect(ledger.detail(for: late) == .init(text: "Depto 5 · 41 días tarde", isLate: true))

    let current = MonthLedger(page: ChargesPage(today: "2026-11-20", period: "2026-11", rows: [], overdue: [earlier]))
    #expect(!current.isPast && current.dueTitle == "Por cobrar")
    #expect(current.dueRows.map(\.id) == ["c0"])
  }

  // MARK: With the fake backend

  nonisolated private static let today = "2026-11-20"
  private func historyAPI() -> FakeAPI {
    FakeAPI(seed: .landlordHistory, now: { MXDate.date(from: Self.today)! })
  }

  @Test func fakeLandlordHistorySpansTwoYearsWithEndedRentals() async {
    let session = makeSession(historyAPI())
    let vm = HistorialViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.history != nil })
    #expect(vm.months.first?.period == "2026-11")
    #expect(vm.months.last?.period == "2025-10")
    #expect(vm.months.count == 14)
    #expect(vm.sections.map(\.label) == ["2026", "2025"])
    #expect(vm.yearTitle == "Cobrado en 2026")
    #expect(vm.yearTotal == HistoryYear(year: "2026", collectedCentavos: 17_712_000, dueCentavos: 20_922_000))

    let byPeriod = Dictionary(uniqueKeysWithValues: vm.months.map { ($0.period, $0) })
    #expect(HistorialViewModel.detail(for: byPeriod["2026-10"]!).text == "1 de 2 pagadas · 1 atrasada")
    #expect(byPeriod["2026-09"] == month("2026-09", paid: 3, of: 3, collected: 2_272_000, due: 2_272_000))
    #expect(byPeriod["2025-10"] == month("2025-10", paid: 2, of: 2, collected: 1_960_000, due: 1_960_000))
    // Sofía's rental ended in April; its months stay.
    #expect(byPeriod["2026-04"]?.chargeCount == 2)
  }

  @Test func eachMonthsRowsAddUpToItsLine() async {
    let api = historyAPI()
    let session = makeSession(api)
    let vm = HistorialViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.history != nil })
    for line in vm.months {
      let detail = HistorialMonthViewModel(session: session, period: line.period)
      detail.start()
      #expect(await eventually { detail.ledger != nil })
      let ledger = detail.ledger!
      #expect(ledger.totalCentavos == line.dueCentavos, "\(line.period)")
      #expect(ledger.paidCentavos == line.collectedCentavos, "\(line.period)")
      #expect(ledger.paidRows.count == line.paidCount, "\(line.period)")
      #expect(ledger.overdueRows.isEmpty)
      detail.stop()
    }
  }

  @Test func monthDetailOfLastMonth() async {
    let session = makeSession(historyAPI())
    let vm = HistorialMonthViewModel(session: session, period: "2026-10")
    #expect(vm.title == "Octubre 2026")
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.ledger != nil })
    let ledger = vm.ledger!
    #expect(ledger.dueTitle == "Sin pagar")
    #expect(ledger.dueRows.map(\.tenantName) == ["Luis Ortega"])
    #expect(ledger.paidRows.map(\.tenantName) == ["Ana López"])
    #expect(ledger.detail(for: ledger.dueRows[0]) == .init(text: "Depto 5 · 41 días tarde", isLate: true))

    let april = HistorialMonthViewModel(session: session, period: "2026-04")
    april.start()
    defer { april.stop() }
    #expect(await eventually { april.ledger != nil })
    #expect(april.ledger!.rows.contains { $0.tenantName == "Sofía Reyes" && $0.leaseEnded })
  }

  @Test func cobrosOffersHistorialOnceThereIsAnEarlierMonth() async throws {
    let seeded = CobrosViewModel(session: makeSession(historyAPI()))
    seeded.start()
    defer { seeded.stop() }
    #expect(await eventually { seeded.content == .list })
    #expect(seeded.hasHistory)

    let api = FakeAPI(bankActivationDelay: nil)
    let session = makeSession(api)
    let fresh = CobrosViewModel(session: session)
    fresh.start()
    defer { fresh.stop() }
    #expect(await eventually { fresh.content != .loading })
    #expect(!fresh.hasHistory)
    let accountId = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    let unitId = try await api.createUnit(token: session.token, label: "Casa", address: nil)
    let tenantId = try await api.createTenant(token: session.token, name: "Ana", phone: "5598765432")
    let today = MXDate.provisionalToday()
    _ = try await api.createLease(
      token: session.token,
      lease: NewLease(
        unitId: unitId, tenantId: tenantId, bankAccountId: accountId, rentCentavos: 1_000_000,
        dueDay: 28, startDate: MXDate.earliestStart(today: today, dueDay: 28)))
    #expect(await eventually { fresh.content == .list })
    // A first rental has only this month (or next): nothing to look back on yet.
    #expect(!fresh.hasHistory)
  }

  @Test func historialNeedsASession() async {
    let session = SessionContext(api: historyAPI(), token: "expired", onError: { Messages.forError($0) })
    let vm = HistorialViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.errorMessage != nil })
    #expect(vm.loadFailedMessage != nil)
    let month = HistorialMonthViewModel(session: session, period: "2026-10")
    month.start()
    defer { month.stop() }
    #expect(await eventually { month.loadFailedMessage != nil })
  }
}
