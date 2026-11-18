import Foundation

/// Calendar dates are `YYYY-MM-DD` strings in Mexico City time (UTC-6 all year, no DST).
public enum MXDate {
  public static let timeZone = TimeZone(secondsFromGMT: -6 * 3600)!

  private static var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = timeZone
    return c
  }

  public static func string(from date: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
  }

  public static func date(from string: String) -> Date? {
    let parts = string.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
  }

  public static func day(of date: Date) -> Int { calendar.component(.day, from: date) }

  public static func period(of dateString: String) -> String { String(dateString.prefix(7)) }

  /// Due date for a period, with day 29-31 clamped to the month's last day.
  public static func dueDate(period: String, dueDay: Int) -> String {
    let parts = period.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 2,
      let first = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)),
      let range = calendar.range(of: .day, in: .month, for: first)
    else { return "\(period)-01" }
    let day = min(max(1, dueDay), range.count)
    return String(format: "%04d-%02d-%02d", parts[0], parts[1], day)
  }

  public static func adding(days: Int, to dateString: String) -> String {
    guard let d = date(from: dateString), let n = calendar.date(byAdding: .day, value: days, to: d) else {
      return dateString
    }
    return string(from: n)
  }

  /// "2026-11-05" -> "5 nov"
  public static func short(_ dateString: String) -> String {
    let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
    let parts = dateString.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...12).contains(parts[1]) else { return dateString }
    return "\(parts[2]) \(months[parts[1] - 1])"
  }

  /// "2026-11" -> "noviembre 2026"
  public static func monthTitle(_ period: String) -> String {
    let months = [
      "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre",
      "noviembre", "diciembre",
    ]
    let parts = period.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 2, (1...12).contains(parts[1]) else { return period }
    return "\(months[parts[1] - 1]) \(parts[0])"
  }
}
