import Foundation
import Testing

@testable import RentacuentaCore

/// Sent invites on Inicio, ended rentals with months left, CoDi®-only receipts, the charge detail's
/// due line and date bounds, the open request expiring on screen, and loads that fail.
@MainActor
@Suite struct UXReviewFixesTests {
  private func firstValue<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async throws -> T {
    for try await value in stream { return value }
    throw APIError.app(code: "NO_ENCONTRADO")
  }

  private func chargeId(_ api: FakeAPI, _ session: SessionContext) async throws -> String {
    let page = try await firstValue(api.charges(token: session.token, period: nil))
    return try #require(page.rows.first).id
  }

  @Test func meDecodesSentInviteCounts() throws {
    let json = #"{"user":{"_id":"u1","phone":"5512345678","name":"R"},"isLandlord":false,"isTenant":false,"sentInvitesTotal":3.0,"sentInvitesPending":1}"#
    let me = try JSONDecoder().decode(MeInfo.self, from: Data(json.utf8))
    #expect(me.sentInvitesTotal == 3 && me.sentInvitesPending == 1)
    let old = #"{"user":{"_id":"u1","phone":"5512345678","name":"R"},"isLandlord":false,"isTenant":false}"#
    let older = try JSONDecoder().decode(MeInfo.self, from: Data(old.utf8))
    #expect(older.sentInvitesTotal == 0 && older.sentInvitesPending == 0)
  }

  @Test func aPendingSentInviteKeepsInicioOnHome() async throws {
    let api = FakeAPI(seed: .landlord)
    let session = makeSession(api)
    let vm = InicioViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .choices })
    let today = MXDate.string(from: Date())
    let created = try await api.createInvite(
      token: session.token,
      invite: NewInvite(
        landlordPhone: "5511110001", unitLabel: "Depto 3", rentCentavos: 1_250_000, dueDay: 5,
        startDate: MXDate.earliestStart(today: today, dueDay: 5)))
    #expect(await eventually { vm.content == .home && vm.pendingSentInvites.count == 1 })
    #expect(await eventually { vm.me?.sentInvitesPending == 1 && vm.me?.sentInvitesTotal == 1 })
    #expect(vm.pendingSentInvites.first?.unitLabel == "Depto 3")

    // Cancelled, it no longer waits for anyone, but Cuenta still lists it.
    try await api.revokeInvite(token: session.token, inviteId: created.inviteId)
    #expect(await eventually { vm.content == .choices && vm.pendingSentInvites.isEmpty })
    #expect(vm.me?.sentInvitesPending == 0 && vm.me?.sentInvitesTotal == 1)
  }

  @Test func anEndedRentalWithAMonthLeftStaysInTuRenta() async throws {
    let api = FakeAPI(seed: .tenant)
    let session = makeSession(api)
    let today = MXDate.string(from: Date())
    let period = MXDate.period(of: today)
    let rentals = try await firstValue(api.tenantRentals(token: session.token))
    let current = try #require(rentals.first?.charges.first { $0.period == period })
    let previous = try #require(rentals.first?.charges.first { $0.period < period })
    let endDate = MXDate.adding(days: -1, to: current.dueDate)
    api.endLease(id: "leases_paying", endDate: endDate)
    api.markChargeUnpaid(id: previous.id)

    let inicio = InicioViewModel(session: session)
    let rentas = RentasViewModel(session: session)
    inicio.start()
    rentas.start()
    defer {
      inicio.stop()
      rentas.stop()
    }
    #expect(await eventually { inicio.payingRentals.first?.dueCharge?.id == previous.id })
    let rental = try #require(inicio.payingRentals.first)
    let status = inicio.status(of: rental)
    #expect(status.text == "Terminó el \(MXDate.short(endDate)) · 1 mes por pagar")
    #expect(status.amountCentavos == previous.amountCentavos && !status.isLate && !status.isPaid)
    // Rentas keeps it with the rentals that ended.
    #expect(await eventually { rentas.isLoaded && rentas.endedRentals.count == 1 })
    #expect(rentas.payingRentals.isEmpty)

    // Once paid, it is history only.
    api.markChargePaid(id: previous.id)
    #expect(await eventually { inicio.payingRentals.isEmpty })
  }

  @Test func landlordSeesRentalsThatEnded() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let rentas = RentasViewModel(session: session)
    rentas.start()
    defer { rentas.stop() }
    #expect(await eventually { rentas.isLoaded && rentas.rentals.count == 1 })
    #expect(rentas.endedLeases.isEmpty)
    let today = MXDate.string(from: Date())
    api.endLease(id: "leases_seed", endDate: today)
    #expect(await eventually { rentas.endedLeases.count == 1 && rentas.rentals.isEmpty })
    #expect(!rentas.isEmpty)
    let ended = try #require(rentas.endedLeases.first)
    #expect(
      RentasViewModel.detail(for: ended, today: today) == "\(ended.unitLabel) · terminó el \(MXDate.short(today))")
  }

  @Test func receiptsOnlyForMonthsPaidWithCoDi() {
    func charge(_ status: ChargeStatus, via: String?) -> LeaseCharge {
      LeaseCharge(id: "c", period: "2026-11", dueDate: "2026-11-05", amountCentavos: 1, status: status, paidVia: via)
    }
    #expect(RentalDetailViewModel.hasReceipt(charge(.paid, via: "codi")))
    #expect(!RentalDetailViewModel.hasReceipt(charge(.paid, via: "declared")))
    #expect(!RentalDetailViewModel.hasReceipt(charge(.late, via: nil)))
    #expect(!RentalDetailViewModel.hasReceipt(charge(.scheduled, via: nil)))
  }

  @Test func chargeDetailDueLineAndPaidDateBounds() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let id = try await chargeId(api, session)
    let vm = ChargeDetailViewModel(session: session, chargeId: id)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.detail != nil })
    let row = try #require(vm.row)
    if row.status != .late {
      // The status line already says when it is due.
      #expect(vm.dueLine == nil)
    }
    #expect(vm.earliestPaidDate == MXDate.addingMonths(-1, to: row.period) + "-01")
    vm.paidDate = vm.earliestPaidDate
    #expect(vm.isPaidDateValid == (vm.earliestPaidDate <= vm.today))
    vm.paidDate = MXDate.adding(days: -1, to: vm.earliestPaidDate)
    #expect(!vm.isPaidDateValid && !vm.canContinue(.date))
    vm.paidDate = vm.today
    #expect(vm.isPaidDateValid)

    api.markChargePaid(id: id)
    #expect(await eventually { vm.detail?.isPaid == true })
    let days = MXDate.days(from: row.dueDate, to: vm.today)
    let expected =
      days == 0 ? "Vence hoy" : "\(days > 0 ? "Venció" : "Vence") el \(MXDate.short(row.dueDate))"
    #expect(vm.dueLine == expected)
  }

  @Test func anOpenRequestExpiringOnScreenOffersDeclaring() async throws {
    // The request was opened almost ten minutes ago, so it expires about a second into the test.
    let opened = Date().addingTimeInterval(-FakeAPI.attemptLifetime + 0.6)
    let api = FakeAPI(seed: .landlordWithLease, now: { opened })
    let session = makeSession(api)
    let id = try await chargeId(api, session)
    api.addAttempt(chargeId: id)
    let vm = ChargeDetailViewModel(session: session, chargeId: id)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.detail?.row.latestAttempt != nil })
    #expect(vm.hasOpenRequest && !vm.canDeclare)
    #expect(await eventually(timeout: .seconds(4)) { vm.canDeclare })
    #expect(!vm.hasOpenRequest)
  }

  @Test func failedLoadsOfferARetry() async {
    let session = SessionContext(
      api: FakeAPI(seed: .landlordWithLease), token: "expired", onError: { Messages.forError($0) })
    let rentas = RentasViewModel(session: session)
    rentas.start()
    #expect(await eventually { rentas.loadFailedMessage != nil })
    rentas.stop()
    rentas.start()
    #expect(rentas.loadFailedMessage == nil)
    rentas.stop()

    let detail = RentalDetailViewModel(session: session, leaseId: "leases_seed", isPaying: false)
    detail.start()
    #expect(await eventually { detail.loadFailedMessage != nil })
    detail.stop()
  }
}
