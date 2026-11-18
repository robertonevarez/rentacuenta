import Foundation
import Testing

@testable import RentacuentaCore

@Suite struct MoneyTests {
  @Test func formatsPesosWithCentavos() {
    #expect(Money.format(centavos: 1_250_000) == "$12,500.00")
    #expect(Money.format(centavos: 1) == "$0.01")
    #expect(Money.format(centavos: 0) == "$0.00")
    #expect(Money.format(centavos: 123_456_789) == "$1,234,567.89")
  }

  @Test(arguments: [
    ("12500", 1_250_000), ("12,500.50", 1_250_050), ("$12 500", 1_250_000), (".5", 50), ("0.01", 1),
    ("12500.", 1_250_000), (" 7.25 ", 725),
  ])
  func parsesPesos(input: String, expected: Int) {
    #expect(Money.parsePesos(input) == expected)
  }

  @Test(arguments: ["", "abc", "1.234", "1.2.3", "-5", ".", "12e3"])
  func rejectsBadAmounts(input: String) {
    #expect(Money.parsePesos(input) == nil)
  }

  @Test func roundsWireNumbers() {
    #expect(Money.centavos(fromWire: 1_249_999.9999) == 1_250_000)
    #expect(Money.centavos(fromWire: 1) == 1)
  }
}

@Suite struct ValidationTests {
  @Test func phone() {
    #expect(Phone.isValid("5512345678"))
    #expect(Phone.isValid("55 1234 5678"))
    #expect(Phone.isValid("55-1234-5678"))
    #expect(!Phone.isValid("551234567"))
    #expect(!Phone.isValid("55123456789"))
    #expect(!Phone.isValid("55123456a8"))
    #expect(!Phone.isValid("+525512345678"))
    #expect(Phone.display("5512345678") == "55 1234 5678")
    #expect(Digits.sanitize("55a12-34 5678999", max: 10) == "5512345678")
  }

  @Test func pin() {
    #expect(PIN.isValid("123456"))
    #expect(!PIN.isValid("12345"))
    #expect(!PIN.isValid("1234567"))
    #expect(!PIN.isValid("12345a"))
  }

  @Test func clabeCheckDigit() {
    #expect(CLABE.checkDigit(for: "01218001582622571") == 3)
    #expect(CLABE.isValid(CLABE.peyTestClabe))
    #expect(CLABE.isValid("002010077777777771"))
    #expect(CLABE.problem("012180015826225714") == .badCheckDigit)
    #expect(CLABE.problem("") == .empty)
    #expect(CLABE.problem("0121800158") == .wrongLength(10))
    #expect(CLABE.problem("01218001582622571x") == .notDigits)
    #expect(CLABE.masked(CLABE.peyTestClabe) == "•••• 5713")
  }

  @Test func clabeMessagesAreSpanish() {
    #expect(CLABE.message(for: .wrongLength(10)) == "La CLABE tiene 18 dígitos. Llevas 10.")
    #expect(CLABE.message(for: .badCheckDigit).contains("último dígito"))
  }
}

@Suite struct MXDateTests {
  @Test func usesMexicoCityDate() {
    let lateNightUTC = Date(timeIntervalSince1970: 1_795_402_800)  // 2026-11-23T03:00:00Z
    #expect(MXDate.string(from: lateNightUTC) == "2026-11-22")
  }

  @Test func clampsDueDay() {
    #expect(MXDate.dueDate(period: "2026-02", dueDay: 31) == "2026-02-28")
    #expect(MXDate.dueDate(period: "2028-02", dueDay: 30) == "2028-02-29")
    #expect(MXDate.dueDate(period: "2026-11", dueDay: 5) == "2026-11-05")
  }

  @Test func formats() {
    #expect(MXDate.short("2026-11-05") == "5 nov")
    #expect(MXDate.monthTitle("2026-11") == "noviembre 2026")
    #expect(MXDate.adding(days: 3, to: "2026-11-29") == "2026-12-02")
  }
}

@Suite struct StatusTests {
  @Test func badgeWords() {
    #expect(Badge(status: .paid, paidVia: "codi").label == "Pagado")
    #expect(Badge(status: .paid, paidVia: "declared").label == "Pagado · declarado")
    #expect(Badge(status: .scheduled, paidVia: nil).label == "Pendiente")
    #expect(Badge(status: .sent, paidVia: nil).label == "Pendiente")
    #expect(Badge(status: .expired, paidVia: nil).label == "Pendiente")
    #expect(Badge(status: .late, paidVia: nil).label == "Atrasado")
    #expect(Badge(status: .late, paidVia: nil).tone == .danger)
  }

  @Test func bankAccountStatus() {
    #expect(BankAccountStatus.active.label == "Activa")
    #expect(BankAccountStatus.processing.label == "En proceso")
    #expect(!BankAccountStatus.registerFailed.isUsable)
    #expect(BankAccountStatus.pending.isUsable)
  }
}

@Suite struct MessagesTests {
  @Test func lockWait() {
    let now = Date(timeIntervalSince1970: 0)
    #expect(Messages.waitText(until: now.addingTimeInterval(15 * 60), now: now) == "15 minutos")
    #expect(Messages.waitText(until: now.addingTimeInterval(14 * 60 + 1), now: now) == "15 minutos")
    #expect(Messages.waitText(until: now.addingTimeInterval(20), now: now) == "1 minuto")
    #expect(Messages.waitText(until: now.addingTimeInterval(3600), now: now) == "1 hora")
    #expect(Messages.waitText(until: now.addingTimeInterval(24 * 3600), now: now) == "24 horas")
  }

  @Test func loginOutcomes() {
    #expect(Messages.login(.wrongPin(attemptsLeft: 3)) == "PIN incorrecto. Te quedan 3 intentos.")
    #expect(Messages.login(.wrongPin(attemptsLeft: 1))!.contains("1 intento"))
    #expect(Messages.login(.noAccount)!.contains("No encontramos"))
  }

  @Test func errorCodes() {
    #expect(Messages.forError(APIError.app(code: "UNIDAD_OCUPADA")) == "Esa unidad ya tiene un contrato activo.")
    #expect(Messages.forError(APIError.server(message: "boom")) == Messages.generic)
    #expect(APIError.app(code: "NO_AUTORIZADO").isUnauthorized)
  }
}
