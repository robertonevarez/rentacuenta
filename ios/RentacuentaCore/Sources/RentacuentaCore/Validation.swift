import Foundation

/// The text limits the backend checks. It measures UTF-16 code units (JavaScript's `length`), not
/// characters, so an emoji can count as 2; trimming happens first, as on the server.
public enum TextLimit {
  public static let personName = 120
  public static let unitLabel = 80
  public static let address = 300
  public static let accountAlias = 255
  public static let holderName = 255
  public static let shareLabel = 60
  public static let note = 200

  public static func length(_ text: String) -> Int {
    text.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count
  }

  public static func fits(_ text: String, _ max: Int) -> Bool { length(text) <= max }

  /// "Máximo 80 caracteres. Llevas 95." once the text is over `max`; nil otherwise.
  public static func hint(_ text: String, _ max: Int) -> String? {
    let n = length(text)
    return n > max ? "Máximo \(max) caracteres. Llevas \(n)." : nil
  }
}

public enum Digits {
  /// Keeps only ASCII digits, capped at `max` characters.
  public static func sanitize(_ text: String, max: Int) -> String {
    String(text.filter(\.isASCIIDigitChar).prefix(max))
  }
}

/// Mexican phone numbers. Since August 2019 every number is 10 digits (area code included) and
/// never starts with 0 or 1. People still paste or autofill older and international forms, so
/// these prefixes are removed when what follows is a 10-digit national number: `+52`, `+52 1`
/// (the old mobile prefix), `00 52` (dialing from abroad), `044` / `045` (old mobile prefixes)
/// and `01` (old long distance). Spaces, dashes, dots, parentheses and other non-digits are ignored.
public enum Phone {
  public static let length = 10
  /// Mexico City (55, 56), Guadalajara (33) and Monterrey (81) have 2-digit area codes and are
  /// written "55 1234 5678"; every other area code has 3 digits: "664 123 4567".
  static let twoDigitAreaCodes: Set<Substring> = ["55", "56", "33", "81"]
  private static let prefixes = ["521", "52", "044", "045", "01"]

  /// The 10-digit national number when `text` is one, with or without a prefix; otherwise its digits.
  public static func normalize(_ text: String) -> String {
    var d = text.filter(\.isASCIIDigitChar)
    if d.count > length + 2, d.hasPrefix("00") { d.removeFirst(2) }
    for prefix in prefixes where d.count == length + prefix.count && d.hasPrefix(prefix) {
      let national = String(d.dropFirst(prefix.count))
      if isNational(national) { return national }
    }
    return d
  }

  public static func isValid(_ text: String) -> Bool { isNational(normalize(text)) }

  /// What a phone field keeps while someone types or pastes: a prefixed number collapses to its
  /// 10 digits as soon as it is complete. Digits stop at 10, except while the start can only be a
  /// prefix (0 or 52), so "044 55…" or "52 1 55…" can be typed out in full.
  public static func input(_ text: String) -> String {
    let d = text.filter(\.isASCIIDigitChar)
    let national = normalize(d)
    if d.count > length, isNational(national) { return national }
    return String(d.prefix(maxDigits(startingWith: d)))
  }

  /// "5512345678" -> "55 1234 5678", "6641234567" -> "664 123 4567"
  public static func display(_ phone: String) -> String {
    let d = normalize(phone)
    guard isNational(d) else { return phone }
    return typing(d)
  }

  /// Groups digits as they are typed, by area code: "55", "55 12", "55 1234 5678"; "66", "664 1",
  /// "664 123 4567". A prefix still being typed is shown as plain digits.
  public static func typing(_ text: String) -> String {
    let d = input(text)
    guard d.count <= length, d.first.map({ $0 != "0" && $0 != "1" }) ?? true else { return d }
    let area = twoDigitAreaCodes.contains(d.prefix(2)) ? 2 : 3
    let groups = [d.prefix(area), d.dropFirst(area).prefix(area == 2 ? 4 : 3), d.dropFirst(6)]
    return groups.filter { !$0.isEmpty }.joined(separator: " ")
  }

  private static func isNational(_ d: String) -> Bool {
    d.count == length && d.allSatisfy(\.isASCIIDigitChar) && d.first.map { $0 != "0" && $0 != "1" } == true
  }

  private static func maxDigits(startingWith d: String) -> Int {
    if d.hasPrefix("00") { return length + 5 }
    if d.hasPrefix("0") || d.hasPrefix("52") { return length + 3 }
    return length
  }
}

/// The 6-digit sign-in code sent by SMS.
public enum SMSCode {
  public static let length = 6

  public static func isValid(_ text: String) -> Bool {
    text.count == length && text.allSatisfy(\.isASCIIDigitChar)
  }
}

public enum CLABE {
  public static let length = 18
  public static let peyTestClabe = "012180015826225713"
  private static let weights = [3, 7, 1]

  public enum Problem: Equatable, Sendable {
    case empty, notDigits, wrongLength(Int), badCheckDigit
  }

  /// Banxico check digit over the first 17 digits (weights 3,7,1 repeating).
  public static func checkDigit(for first17: String) -> Int? {
    let digits = first17.compactMap(\.wholeNumberValue)
    guard digits.count == 17, first17.allSatisfy(\.isASCIIDigitChar) else { return nil }
    let sum = digits.enumerated().reduce(0) { acc, item in
      acc + (item.element * weights[item.offset % 3]) % 10
    }
    return (10 - sum % 10) % 10
  }

  public static func problem(_ text: String) -> Problem? {
    if text.isEmpty { return .empty }
    guard text.allSatisfy(\.isASCIIDigitChar) else { return .notDigits }
    guard text.count == length else { return .wrongLength(text.count) }
    guard let expected = checkDigit(for: String(text.prefix(17))),
      expected == text.last?.wholeNumberValue
    else { return .badCheckDigit }
    return nil
  }

  public static func isValid(_ text: String) -> Bool { problem(text) == nil }

  public static func message(for problem: Problem) -> String {
    switch problem {
    case .empty: return "Escribe tu CLABE de 18 dígitos."
    case .notDigits: return "La CLABE solo lleva números."
    case .wrongLength(let n): return "La CLABE tiene 18 dígitos. Llevas \(n)."
    case .badCheckDigit: return "Revisa la CLABE: el último dígito no coincide."
    }
  }

  /// Shows only the last 4 digits: "•••• 5713".
  public static func masked(_ clabe: String) -> String {
    "•••• \(clabe.suffix(4))"
  }
}
