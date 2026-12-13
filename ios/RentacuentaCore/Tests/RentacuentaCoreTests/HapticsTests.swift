import Foundation
import Testing

@testable import RentacuentaCore

private func firstValue<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async throws -> T {
  for try await value in stream { return value }
  throw APIError.app(code: "NO_ENCONTRADO")
}

/// What drives the haptics: live transitions (money) and submit outcomes (confirm, failure).
@MainActor
@Suite struct HapticsTests {
  private var today: String { MXDate.string(from: Date()) }
  private var period: String { MXDate.period(of: today) }

  private func row(_ id: String, _ status: ChargeStatus, via: String? = nil) -> ChargeRow {
    ChargeRow(
      id: id, leaseId: "l1", unitLabel: "Depto 3", tenantName: "Ana", period: "2026-11", dueDate: "2026-11-05",
      amountCentavos: 1_250_000, status: status, paidVia: via, paidDate: status == .paid ? "2026-11-05" : nil)
  }

  // MARK: LiveTransition

  @Test func theFirstValueIsOnlyABaseline() {
    var transition = LiveTransition()
    // Already paid when the subscription starts: never counts.
    #expect(transition.observe(waiting: ["a", "b"], reached: ["c"]) == 0)
    #expect(transition.observe(waiting: ["b", "d"], reached: ["a", "c"]) == 1)
    // "d" was waiting and arrives; "e" is new and arrives already there, so it doesn't count.
    #expect(transition.observe(waiting: ["b"], reached: ["a", "c", "d", "e"]) == 1)
    #expect(transition.count == 2)
    transition.reset()
    #expect(transition.observe(waiting: [], reached: ["a", "b", "c", "d", "e"]) == 0)
    #expect(transition.count == 2)
  }

  @Test func onlyCoDiPaymentsCountAsMoney() {
    var transition = LiveTransition()
    transition.observe(charges: [row("a", .sent), row("b", .late), row("c", .scheduled)])
    let next = [row("a", .paid, via: "declared"), row("b", .paid, via: "codi"), row("c", .scheduled)]
    #expect(transition.observe(charges: next) == 1)
    // Seeing the same paid charges again adds nothing.
    #expect(transition.observe(charges: next) == 0)
    #expect(transition.count == 1)
  }

  // MARK: Cobros

  @Test func cobrosCountsACoDiPaymentOnceAndNeverOnLoad() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let current = try #require(try await firstValue(api.charges(token: session.token, period: nil)).rows.first)
    // Paid before the screen opens: loading it is not money arriving.
    api.markChargePaid(id: current.id)
    let vm = CobrosViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .list && vm.paidRows.count == 1 })
    #expect(vm.paidTransition.count == 0)

    api.markChargeUnpaid(id: current.id)
    #expect(await eventually { vm.paidRows.isEmpty })
    api.markChargePaid(id: current.id)
    #expect(await eventually { vm.paidTransition.count == 1 })

    // Subscribing again (coming back to the tab, pull to refresh) rereads the paid month: silent.
    vm.stop()
    vm.start()
    try await Task.sleep(for: .milliseconds(200))
    #expect(vm.paidRows.count == 1 && vm.paidTransition.count == 1)
  }

  @Test func cobrosIgnoresAMonthMarkedPaidWithoutCoDi() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let current = try #require(try await firstValue(api.charges(token: session.token, period: nil)).rows.first)
    api.markChargeUnpaid(id: current.id)
    let vm = CobrosViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.content == .list && vm.paidRows.isEmpty })

    _ = try await api.declarePayment(
      token: session.token, chargeId: current.id, paidDate: today, method: .efectivo, note: nil)
    #expect(await eventually { vm.paidRows.count == 1 })
    #expect(vm.paidTransition.count == 0)
  }

  // MARK: Rental detail

  @Test func rentalDetailCountsAMonthPaidWhileOpen() async throws {
    let api = FakeAPI(seed: .landlordWithLease)
    let session = makeSession(api)
    let history = try await firstValue(api.leaseCharges(token: session.token, leaseId: "leases_seed"))
    let lastMonth = try #require(history.first { $0.period == MXDate.addingMonths(-1, to: period) })
    let current = try #require(history.first { $0.period == period })
    api.markChargeUnpaid(id: lastMonth.id)
    api.markChargeUnpaid(id: current.id)
    let vm = RentalDetailViewModel(session: session, leaseId: "leases_seed")
    vm.start()
    defer { vm.stop() }
    #expect(await eventually { vm.charges?.first { $0.id == lastMonth.id }.map { $0.status != .paid } == true })
    #expect(vm.paidTransition.count == 0)

    api.markChargePaid(id: lastMonth.id)
    #expect(await eventually { vm.paidTransition.count == 1 })
    _ = try await api.declarePayment(
      token: session.token, chargeId: current.id, paidDate: vm.today, method: .transferencia, note: nil)
    #expect(await eventually { vm.charges?.first { $0.id == current.id }?.status == .paid })
    #expect(vm.paidTransition.count == 1)
  }

  // MARK: CLABE activation

  @Test func aClabeTurningActiveCountsOnce() async throws {
    let api = FakeAPI(seed: .landlordWithLease, bankActivationDelay: nil)
    let session = makeSession(api)
    let vm = AccountsViewModel(session: session)
    vm.start()
    defer { vm.stop() }
    // The seeded CLABE is already active: loading it plays nothing.
    #expect(await eventually { vm.accounts?.isEmpty == false })
    #expect(vm.activationTransition.count == 0)

    let id = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Nómina", holderName: "R", clabe: "002010077777777771", entity: .person))
    #expect(await eventually { vm.accounts?.first { $0.id == id }?.status == .pending })
    #expect(vm.activationTransition.count == 0)
    api.setAccountStatus(id: id, status: .active)
    #expect(await eventually { vm.activationTransition.count == 1 })

    // One that CoDi® rejects just stops waiting.
    let other = try await api.registerBankAccount(
      token: session.token,
      account: NewBankAccount(alias: "Ahorro", holderName: "R", clabe: "002010077777777784", entity: .person))
    #expect(await eventually { vm.accounts?.first { $0.id == other }?.status == .pending })
    api.setAccountStatus(id: other, status: .error)
    #expect(await eventually { vm.accounts?.first { $0.id == other }?.status == .error })
    #expect(vm.activationTransition.count == 1)
  }

  // MARK: Submit outcomes

  @Test func eachWrongCodeIsOneFailure() async {
    let vm = PhoneSignInViewModel(api: FakeAPI())
    vm.phone = FakeAPI.demoPhone
    #expect(await vm.requestCode())
    #expect(vm.outcomes == SubmitOutcomes())
    vm.code = "000000"
    #expect(await vm.verify() == nil)
    #expect(vm.outcomes.failures == 1)
    vm.code = "000000"
    #expect(await vm.verify() == nil)
    #expect(vm.outcomes.failures == 2)
    vm.code = FakeAPI.demoCode
    #expect(await vm.verify() != nil)
    // Signing in is felt as the app changing; it adds no confirm.
    #expect(vm.outcomes.failures == 2 && vm.outcomes.successes == 0)
  }

  @Test func aSavedClabeConfirmsAndARepeatedOneFails() async {
    let session = makeSession(FakeAPI(seed: .landlord, bankActivationDelay: nil))
    let vm = AddClabeViewModel(session: session, holderName: "Roberto")
    vm.clabe = CLABE.peyTestClabe
    #expect(await vm.save() != nil)
    #expect(vm.outcomes.successes == 1 && vm.outcomes.failures == 0)
    #expect(await vm.save() == nil)
    #expect(vm.errorMessage == "Ya agregaste esta CLABE.")
    #expect(vm.outcomes.successes == 1 && vm.outcomes.failures == 1)
  }
}
