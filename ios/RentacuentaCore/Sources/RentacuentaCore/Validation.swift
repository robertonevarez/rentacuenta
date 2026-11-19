import Foundation

public enum Digits {
  /// Keeps only ASCII digits, capped at `max` characters.
  public static func sanitize(_ text: String, max: Int) -> String {
    String(text.filter(\.isASCIIDigitChar).prefix(max))
  }
}

public enum Phone {
  public static let length = 10

  public static func normalize(_ text: String) -> String {
    text.filter(\.isASCIIDigitChar)
  }

  /// Exactly 10 digits once spaces and dashes are removed. No country code.
  public static func isValid(_ text: String) -> Bool {
    let compact = text.filter { !$0.isWhitespace && $0 != "-" }
    return compact.count == length && compact.allSatisfy(\.isASCIIDigitChar)
  }

  /// "5512345678" -> "55 1234 5678"
  public static func display(_ phone: String) -> String {
    let d = normalize(phone)
    guard d.count == length else { return phone }
    return typing(d)
  }

  /// Groups digits as they are typed, the way Mexican mobile numbers are written: "55",
  /// "55 12", "55 1234 5", "55 1234 5678". Anything that isn't a digit is dropped and the result
  /// stops at 10 digits.
  public static func typing(_ text: String) -> String {
    let d = Digits.sanitize(text, max: length)
    let groups = [d.prefix(2), d.dropFirst(2).prefix(4), d.dropFirst(6)].filter { !$0.isEmpty }
    return groups.joined(separator: " ")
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
