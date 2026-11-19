import RentacuentaCore
import SwiftUI

extension Binding where Value == String {
  /// Shows a 10-digit phone grouped as "55 1234 5678" while the bound value keeps only digits.
  func phoneFormatted() -> Binding<String> {
    Binding(
      get: { Phone.typing(wrappedValue) },
      set: { wrappedValue = Digits.sanitize($0, max: Phone.length) })
  }
}
