import RentacuentaCore
import SwiftUI

extension Binding where Value == String {
  /// Shows a phone grouped by area code ("55 1234 5678", "664 123 4567") while the bound value
  /// keeps only digits. Pasted or autofilled numbers with +52, 044, 01 and the like collapse to 10.
  func phoneFormatted() -> Binding<String> {
    Binding(
      get: { Phone.typing(wrappedValue) },
      set: { wrappedValue = Phone.input($0) })
  }
}
