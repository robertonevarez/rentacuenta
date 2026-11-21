import Foundation
import Testing

@testable import RentacuentaCore

@MainActor
@Suite struct InicioViewModelTests {
  @Test func newPersonPicksAStart() async {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .landlord)))
    #expect(vm.content == .loading)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .choices })
    #expect(!vm.collects && !vm.pays)
  }

  @Test func addingACLABEMovesToCobrosSetup() async throws {
    let api = FakeAPI(seed: .landlord, bankActivationDelay: nil)
    let session = makeSession(api)
    let vm = InicioViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .choices })
    _ = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Rentas", holderName: "R", clabe: CLABE.peyTestClabe, entity: .person))
    #expect(await eventually { vm.content == .home && vm.collects })
    #expect(await eventually { vm.cobros.nextStep?.kind == .rental })
  }

  @Test func failedLoadKeepsItsErrorUntilARetry() async {
    let session = SessionContext(api: FakeAPI(seed: .landlordWithLease), token: "expired", onError: { Messages.forError($0) })
    let vm = InicioViewModel(session: session)
    vm.start()
    #expect(await eventually { vm.errorMessage != nil && vm.cobros.errorMessage != nil })
    // The screen shows this error with "Reintentar" instead of loading forever.
    #expect(vm.content == .loading)
    vm.stop()
    vm.start()
    #expect(vm.errorMessage == nil && vm.cobros.errorMessage == nil)
    vm.stop()
  }

  @Test func landlordOnlySeesCobros() async {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .landlordWithLease)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home && vm.cobros.content == .list })
    #expect(vm.collects && !vm.pays)
  }

  @Test func tenantOnlySeesTuRenta() async {
    let vm = InicioViewModel(session: makeSession(FakeAPI(seed: .tenant)))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home })
    #expect(!vm.collects && vm.pays)
    let rental = vm.payingRentals[0]
    #expect(rental.unitLabel == "Casa Coyoacán")
    #expect(rental.landlordName == "María Fernández")
    #expect(rental.charges.count == 6)
    #expect(vm.status(of: rental).amountCentavos == 980_000)
    #expect(!vm.status(of: rental).isPaid)
  }

  @Test func bothStacksTuRentaAndCobros() async throws {
    let api = FakeAPI(seed: .both)
    let vm = InicioViewModel(session: makeSession(api))
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .home && vm.pays && vm.cobros.content == .list })
    #expect(vm.collects)
    #expect(vm.cobros.dueRows.map(\.tenantName) == ["Ana López"])

    let current = try #require(vm.payingRentals[0].charges.first)
    api.markChargePaid(id: current.id)
    #expect(await eventually { vm.payingRentals.first.map { vm.status(of: $0).isPaid } == true })
  }

  @Test func rentStatusWording() {
    func rental(_ charges: [LeaseCharge], start: String = "2026-01-01") -> TenantRental {
      TenantRental(
        leaseId: "l", unitLabel: "Casa", landlordName: "María", rentCentavos: 980_000, dueDay: 5, startDate: start,
        charges: charges)
    }
    func charge(_ period: String, _ status: ChargeStatus, paid: String? = nil) -> LeaseCharge {
      LeaseCharge(
        id: period, period: period, dueDate: "\(period)-05", amountCentavos: 980_000, status: status,
        paidVia: status == .paid ? "codi" : nil, paidDate: paid)
    }
    let october = charge("2026-10", .paid, paid: "2026-10-04")

    #expect(rental([charge("2026-11", .scheduled), october]).status(today: "2026-11-02").text == "Vence el 5 nov")
    #expect(rental([charge("2026-11", .sent), october]).status(today: "2026-11-05").text == "Vence hoy")
    #expect(rental([charge("2026-11", .sent), october]).status(today: "2026-11-07").text == "Venció el 5 nov")
    let late = rental([charge("2026-11", .late), october]).status(today: "2026-11-09")
    #expect(late.text == "4 días tarde" && late.isLate && !late.isPaid)
    let expired = rental([charge("2026-11", .expired), october]).status(today: "2026-11-07")
    #expect(expired.text == "Venció el 5 nov" && !expired.isLate)

    let paid = rental([charge("2026-11", .paid, paid: "2026-11-03"), october]).status(today: "2026-11-19")
    #expect(paid.text == "Pagada el 3 nov · la próxima vence el 5 dic")
    #expect(paid.isPaid && !paid.isLate)

    #expect(rental([], start: "2026-12-01").status(today: "2026-11-19").text == "Tu primer pago vence el 5 dic")
    #expect(rental([], start: "2026-11-19").status(today: "2026-11-19").text == "Tu primer pago vence el 5 dic")
    #expect(rental([], start: "2026-11-02").status(today: "2026-11-02").text == "Tu primer pago vence el 5 nov")
  }

  @Test func rentasAndDetailIncludeRentalsYouPay() async throws {
    // María's pay day is 3 days after the seed's date, so November isn't due yet and doesn't count.
    let session = makeSession(FakeAPI(seed: .both, now: { MXDate.date(from: "2026-11-10")! }))
    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.isLoaded && !rentas.payingRentals.isEmpty })
    #expect(rentas.rentals.map(\.tenantName) == ["Ana López"])
    #expect(rentas.payingRentals.map(\.landlordName) == ["María Fernández"])
    #expect(rentas.labelsSections)

    let detail = RentalDetailViewModel(session: session, leaseId: rentas.payingRentals[0].leaseId, isPaying: true)
    detail.start()
    defer { detail.stop() }
    #expect(await eventually { detail.paidRental != nil && detail.charges?.count == 6 })
    #expect(detail.lease == nil && !detail.isGone)
    #expect(detail.summary == "5 de 5 meses pagados")
  }

  @Test func tenantRentalsNeverIncludeOtherPeoplesLeases() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let vm = RentasViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.isLoaded })
    #expect(vm.payingRentals.isEmpty)
  }
}
