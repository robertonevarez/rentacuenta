import Foundation

/// Money is always integer centavos; pesos only appear at input and display time.
public enum Money {
  public static let locale = Locale(identifier: "es_MX")

  private static func formatter(fractionDigits: Int) -> NumberFormatter {
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = .currency
    f.currencyCode = "MXN"
    f.currencySymbol = "$"
    f.minimumFractionDigits = fractionDigits
    f.maximumFractionDigits = fractionDigits
    return f
  }

  /// 1_250_000 -> "$12,500.00"
  public static func format(centavos: Int) -> String {
    let value = Decimal(centavos) / 100
    return formatter(fractionDigits: 2).string(from: value as NSDecimalNumber) ?? "$0.00"
  }

  /// Drops the centavos when there are none: 1_250_000 -> "$12,500", 1_250_050 -> "$12,500.50".
  public static func short(centavos: Int) -> String {
    guard centavos % 100 == 0 else { return format(centavos: centavos) }
    let value = Decimal(centavos / 100)
    return formatter(fractionDigits: 0).string(from: value as NSDecimalNumber) ?? "$0"
  }

  /// How VoiceOver should say an amount: 1_250_000 -> "12,500 pesos", 1_250_050 -> "12,500 pesos con
  /// 50 centavos", 1 -> "1 centavo".
  public static func spoken(centavos: Int) -> String {
    let pesos = centavos / 100, cents = centavos % 100
    let grouped = NumberFormatter()
    grouped.locale = locale
    grouped.numberStyle = .decimal
    let pesoText = "\(grouped.string(from: pesos as NSNumber) ?? String(pesos)) \(pesos == 1 ? "peso" : "pesos")"
    let centText = "\(cents) \(cents == 1 ? "centavo" : "centavos")"
    if cents == 0 { return pesoText }
    if pesos == 0 { return centText }
    return "\(pesoText) con \(centText)"
  }

  /// Parses what a person types for an amount in pesos ("12500", "12,500.50", "$12 500") into centavos.
  /// Returns nil for empty, negative, malformed or more-than-2-decimal input.
  public static func parsePesos(_ text: String) -> Int? {
    var raw = text
      .replacingOccurrences(of: "$", with: "")
      .replacingOccurrences(of: " ", with: "")
      .replacingOccurrences(of: "\u{00A0}", with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    // "1500,50" is a decimal comma (common on Spanish keyboards); "1,500" stays a thousands separator.
    if !raw.contains("."), raw.filter({ $0 == "," }).count == 1, let comma = raw.firstIndex(of: ","),
      (1...2).contains(raw.distance(from: raw.index(after: comma), to: raw.endIndex))
    {
      raw.replaceSubrange(comma...comma, with: ".")
    }
    let cleaned = raw.replacingOccurrences(of: ",", with: "")
    guard !cleaned.isEmpty else { return nil }
    let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count <= 2 else { return nil }
    let whole = String(parts[0])
    let fraction = parts.count == 2 ? String(parts[1]) : ""
    guard !(whole.isEmpty && fraction.isEmpty) else { return nil }
    guard whole.allSatisfy(\.isASCIIDigitChar), fraction.allSatisfy(\.isASCIIDigitChar) else { return nil }
    guard fraction.count <= 2, whole.count <= 12 else { return nil }
    let pesos = Int(whole.isEmpty ? "0" : whole) ?? 0
    let paddedFraction = fraction.padding(toLength: 2, withPad: "0", startingAt: 0)
    let cents = Int(paddedFraction) ?? 0
    return pesos * 100 + cents
  }

  /// Convex numbers arrive as Double; round so 1250000.0000001 still means 1,250,000 centavos.
  public static func centavos(fromWire value: Double) -> Int {
    Int(value.rounded())
  }
}

extension Character {
  var isASCIIDigitChar: Bool { self >= "0" && self <= "9" }
}
