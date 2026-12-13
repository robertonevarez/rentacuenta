import Foundation
import Testing

@testable import RentacuentaCore

@Suite struct MoneyTests {
  @Test func formatsPesosWithCentavos() {
    #expect(Money.format(centavos: 1_250_000) == "$12,500.00")
    #expect(Money.format(centavos: 1) == "$0.01")
    #expect(Money.format(centavos: 0) == "$0.00")
    #expect(Money.short(centavos: 1_250_000) == "$12,500")
    #expect(Money.short(centavos: 1_250_050) == "$12,500.50")
    #expect(Money.short(centavos: 1) == "$0.01")
    #expect(Money.short(centavos: 0) == "$0")
    #expect(Money.format(centavos: 123_456_789) == "$1,234,567.89")
  }

  @Test(arguments: [
    ("12500", 1_250_000), ("12,500.50", 1_250_050), ("$12 500", 1_250_000), (".5", 50), ("0.01", 1),
    ("12500.", 1_250_000), (" 7.25 ", 725), ("1500,50", 150_050), ("1500,5", 150_050), ("1,500", 150_000),
    ("$1,500,000", 150_000_000),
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
  @Test(arguments: [
    "5512345678", "55 1234 5678", "55-1234-5678", "55.1234.5678", "(55) 1234-5678", "(55)12345678",
    "+52 55 1234 5678", "+525512345678", "52 55 1234 5678", "+52 1 55 1234 5678", "+5215512345678",
    "0052 55 1234 5678", "00 52 1 55 1234 5678", "044 55 1234 5678", "045 55 1234 5678",
    "01 55 1234 5678", "Tel: 55 1234 5678", "\u{202A}+52 55 1234 5678\u{202C}", " 55\u{00A0}1234\u{00A0}5678 ",
  ])
  func phoneFormatsNormalizeToTenDigits(_ text: String) {
    #expect(Phone.isValid(text))
    #expect(Phone.normalize(text) == "5512345678")
    #expect(Phone.input(text) == "5512345678")
    #expect(Phone.display(text) == "55 1234 5678")
  }

  @Test(arguments: [
    "", "551234567", "55123456789", "55123456a8", "0551234567", "1551234567", "+1 415 555 0100",
    "52 1551234567", "+52 0 55 1234 5678", "123",
  ])
  func phoneRejectsNonNationalNumbers(_ text: String) {
    #expect(!Phone.isValid(text))
  }

  @Test func phoneGroupsByAreaCode() {
    #expect(Phone.display("5512345678") == "55 1234 5678")
    #expect(Phone.display("5612345678") == "56 1234 5678")
    #expect(Phone.display("3312345678") == "33 1234 5678")
    #expect(Phone.display("8112345678") == "81 1234 5678")
    #expect(Phone.display("6641234567") == "664 123 4567")
    #expect(Phone.display("+52 222 123 4567") == "222 123 4567")
    #expect(Phone.display("123") == "123")
  }

  @Test func phoneTypingGroupsAsYouGo() {
    #expect(Phone.typing("") == "")
    #expect(Phone.typing("5") == "5")
    #expect(Phone.typing("55") == "55")
    #expect(Phone.typing("551") == "55 1")
    #expect(Phone.typing("551234") == "55 1234")
    #expect(Phone.typing("5512345") == "55 1234 5")
    #expect(Phone.typing("55123456789") == "55 1234 5678")
    #expect(Phone.typing("66") == "66")
    #expect(Phone.typing("664") == "664")
    #expect(Phone.typing("6641") == "664 1")
    #expect(Phone.typing("664123") == "664 123")
    #expect(Phone.typing("6641234") == "664 123 4")
    #expect(Phone.typing("66412345678") == "664 123 4567")
    #expect(Phone.typing("044") == "044")
  }

  /// Feeds digits one at a time through the field's get/set round trip, as the keyboard does.
  private func typeIntoField(_ keys: String) -> (shown: String, stored: String) {
    var stored = ""
    for key in keys { stored = Phone.input(Phone.typing(stored) + String(key)) }
    return (Phone.typing(stored), stored)
  }

  @Test(arguments: [
    ("5512345678", "55 1234 5678"), ("6641234567", "664 123 4567"), ("525512345678", "55 1234 5678"),
    ("5215512345678", "55 1234 5678"), ("0445512345678", "55 1234 5678"), ("015512345678", "55 1234 5678"),
    ("00525512345678", "55 1234 5678"), ("005215512345678", "55 1234 5678"),
  ])
  func phoneTypedKeyByKey(_ keys: String, _ shown: String) {
    let result = typeIntoField(keys)
    #expect(result.shown == shown)
    #expect(Phone.isValid(result.stored))
    #expect(Phone.normalize(result.stored) == shown.filter(\.isNumber))
  }

  @Test func phoneStopsAtTenDigitsForPlainNumbers() {
    #expect(typeIntoField("551234567899").stored == "5512345678")
    #expect(typeIntoField("664123456789").stored == "6641234567")
  }

  @Test func digitsSanitize() {
    #expect(Digits.sanitize("55a12-34 5678999", max: 10) == "5512345678")
  }
  @Test func smsCode() {
    #expect(SMSCode.isValid("123456"))
    #expect(!SMSCode.isValid("12345"))
    #expect(!SMSCode.isValid("1234567"))
    #expect(!SMSCode.isValid("12345a"))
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
    #expect(MXDate.monthName("2026-11") == "noviembre")
    #expect(MXDate.monthInitial("2026-11") == "N")
    #expect(MXDate.addingMonths(1, to: "2026-12") == "2027-01")
    #expect(MXDate.addingMonths(-11, to: "2026-11") == "2025-12")
    #expect(MXDate.days(from: "2026-11-05", to: "2026-11-09") == 4)
    #expect(MXDate.days(from: "2026-11-30", to: "2026-12-01") == 1)
    #expect(MXDate.days(from: "2026-11-09", to: "2026-11-05") == -4)
    #expect(MXDate.adding(days: 3, to: "2026-11-29") == "2026-12-02")
  }
}

@Suite struct StatusTests {
  @Test func badgeWords() {
    #expect(Badge(status: .paid, paidVia: "codi").label == "Pagado")
    #expect(Badge(status: .paid, paidVia: "declared").label == "Pagado · sin CoDi®")
    #expect(Badge(status: .scheduled, paidVia: nil).label == "Pendiente")
    #expect(Badge(status: .sent, paidVia: nil).label == "Pendiente")
    #expect(Badge(status: .expired, paidVia: nil).label == "Pendiente")
    #expect(Badge(status: .late, paidVia: nil).label == "Atrasado")
    #expect(Badge(status: .late, paidVia: nil).tone == .danger)
  }

  @Test func bankAccountStatus() {
    #expect(BankAccountStatus.active.label == "Activa")
    #expect(BankAccountStatus.processing.label == "En validación")
    #expect(!BankAccountStatus.registerFailed.isUsable)
    #expect(BankAccountStatus.pending.isUsable)
  }
}

@Suite struct MessagesTests {
  @Test func verifyOutcomes() {
    #expect(Messages.verify(.wrongCode(attemptsLeft: 3)) == "Código incorrecto. Te quedan 3 intentos.")
    #expect(Messages.verify(.wrongCode(attemptsLeft: 1))!.contains("1 intento"))
    #expect(Messages.verify(.expired) == Messages.codeExpired)
    #expect(Messages.verify(.needsName(signupToken: "t")) == nil)
    #expect(Messages.forCode("CODIGO_VENCIDO") == Messages.codeExpired)
  }

  @Test func errorCodes() {
    #expect(Messages.forError(APIError.app(code: "UNIDAD_OCUPADA")) == "Esa propiedad ya tiene una renta activa.")
    #expect(Messages.forError(APIError.server(message: "boom")) == Messages.generic)
    #expect(APIError.app(code: "NO_AUTORIZADO").isUnauthorized)
  }
}
