import Foundation
import Testing

@testable import RentacuentaCore

@MainActor
@Suite struct TextTabsTests {
  private func firstLease(_ api: FakeAPI, _ session: SessionContext) async throws -> LeaseItem {
    for try await leases in api.leases(token: session.token) {
      if let lease = leases.first { return lease }
    }
    throw APIError.app(code: "SIN_RENTA")
  }

  @Test func tabTitles() {
    #expect(InicioTab.allCases.map(\.title) == ["Este mes", "Historial"])
    #expect(RentalTab.allCases.map(\.title) == ["Pagos", "Renta"])
  }

  @Test func inicioHasNoTabsBeforeThereIsAnEarlierMonth() async throws {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home && vm.cobros.content == .list })
    let page = try #require(vm.cobros.page)
    vm.cobros.page = ChargesPage(today: page.today, period: page.period, rows: page.rows, overdue: page.overdue)
    #expect(vm.tabs.isEmpty)
    // A "Historial" left chosen can't hide the home once the tabs are gone.
    #expect(vm.visibleTab(.history) == .month)
    #expect(vm.sections(on: .history) == [.cobros])
    #expect(vm.showsPrimary(on: .history))
  }

  @Test func someoneWhoOnlyPaysHasNoTabs() async {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .tenant)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home && vm.pays })
    #expect(vm.tabs.isEmpty)
    #expect(vm.sections(on: .month).contains(.paying))
    #expect(!vm.sections(on: .month).contains(.cobros))
  }

  @Test func landlordWithHistoryGetsEsteMesAndHistorial() async {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .landlordHistory)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home && vm.cobros.hasHistory })
    #expect(vm.tabs == [.month, .history])
    #expect(vm.sections(on: .month).contains(.cobros))
    #expect(!vm.sections(on: .month).contains(.history))
    #expect(vm.sections(on: .history) == [.history])
    #expect(vm.showsPrimary(on: .month))
    #expect(!vm.showsPrimary(on: .history))
  }

  @Test func tuRentaStaysOnEsteMesForSomeoneWhoAlsoCollects() async throws {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .both)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home && vm.pays && vm.cobros.content == .list })
    let page = try #require(vm.cobros.page)
    vm.cobros.page = ChargesPage(
      today: page.today, period: page.period, rows: page.rows, overdue: page.overdue, hasHistory: true)
    #expect(vm.tabs == [.month, .history])
    let month = vm.sections(on: .month)
    #expect(month.firstIndex(of: .paying)! < month.firstIndex(of: .cobros)!)
    #expect(vm.sections(on: .history) == [.history])
    // The pinned "Pagar" belongs to "Este mes" too.
    #expect(!vm.showsPrimary(on: .history))
  }

  @Test func rentalDetailSplitsPagosAndRenta() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await firstLease(api, session)
    let detail = RentalDetailViewModel(session: session, leaseId: lease.id)
    #expect(detail.tabs.isEmpty)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.lease != nil && detail.charges != nil && detail.tenantLinkLoaded })
    #expect(detail.tabs == [.payments, .rental])

    let payments = detail.sections(on: .payments)
    #expect(payments.contains(.months) && payments.contains(.extras))
    #expect(payments.contains(.due) == (detail.dueCharge != nil))
    #expect(payments.contains(.payments) == !detail.payments.isEmpty)
    #expect(!payments.contains(.terms) && !payments.contains(.end))
    #expect(detail.sections(on: .rental) == [.terms, .tenantLink, .end])

    #expect(detail.showsPrimary(on: .payments) == (detail.dueCharge != nil))
    #expect(!detail.showsPrimary(on: .rental))
  }

  @Test func anEndedRentalHasNoTerminarRenta() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let lease = try await firstLease(api, session)
    api.endLease(id: lease.id, endDate: MXDate.provisionalToday())
    let detail = RentalDetailViewModel(session: session, leaseId: lease.id)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.lease?.status == "ended" && detail.charges != nil && detail.tenantLinkLoaded })
    #expect(detail.tabs == [.payments, .rental])
    #expect(!detail.sections(on: .rental).contains(.end))
    #expect(!detail.sections(on: .payments).contains(.due))
    #expect(!detail.showsPrimary(on: .payments))
  }

  @Test func tenantDetailKeepsTheSameSplit() async throws {
    let session = makeSession(FakeAPI(seed: .tenant))
    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { !rentas.payingRentals.isEmpty })
    let detail = RentalDetailViewModel(session: session, leaseId: rentas.payingRentals[0].leaseId, isPaying: true)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.paidRental != nil })
    #expect(detail.tabs == [.payments, .rental])
    #expect(detail.sections(on: .rental) == [.terms])
    let payments = detail.sections(on: .payments)
    #expect(payments.contains(.months) && payments.contains(.payments))
    #expect(payments.contains(.due) == (detail.dueCharge != nil))
  }
}
