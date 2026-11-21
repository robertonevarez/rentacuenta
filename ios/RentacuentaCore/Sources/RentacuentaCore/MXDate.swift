import Foundation

/// Calendar dates are `YYYY-MM-DD` strings in Mexico City time (UTC-6 all year, no DST).
public enum MXDate {
  public static let timeZone = TimeZone(secondsFromGMT: -6 * 3600)!

  private static var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = timeZone
    return c
  }

  /// The phone's date, shown only until the backend's date (`appState:today`, or a list's `today`)
  /// arrives. Every screen that needs "today" starts here and switches to the server's value, so this
  /// is the one place the app reads the phone's calendar for it.
  public static func provisionalToday(now: Date = Date()) -> String { string(from: now) }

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

  /// The day as a date picker shows it: noon of that calendar day in `calendar` (the phone's), so a
  /// picker in any time zone selects the same day the string names.
  public static func pickerDate(from string: String, calendar: Calendar = .current) -> Date? {
    let parts = string.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
  }

  /// The calendar day a date picker selected, read in `calendar` (the phone's).
  public static func string(fromPicker date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
  }

  /// The first day a new rental can start: today, or the 1st of next month when this month's pay
  /// day has passed, so it never opens with an overdue charge (`leaseStartDateFor` in the backend).
  public static func earliestStart(today: String, dueDay: Int) -> String {
    let period = period(of: today)
    if dueDate(period: period, dueDay: dueDay) >= today { return today }
    return addingMonths(1, to: period) + "-01"
  }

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

  /// Calendar days from `from` to `to`; negative when `to` is earlier.
  public static func days(from: String, to: String) -> Int {
    guard let a = date(from: from), let b = date(from: to) else { return 0 }
    return calendar.dateComponents([.day], from: a, to: b).day ?? 0
  }

  /// "2026-11" plus 1 -> "2026-12"; minus 11 -> "2025-12".
  public static func addingMonths(_ months: Int, to period: String) -> String {
    let parts = period.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 2 else { return period }
    let index = parts[0] * 12 + (parts[1] - 1) + months
    return String(format: "%04d-%02d", index / 12, index % 12 + 1)
  }

  /// "2026-11" -> "N", for the twelve-month strip.
  public static func monthInitial(_ period: String) -> String {
    String(monthTitle(period).prefix(1)).uppercased(with: Money.locale)
  }

  /// "2026-11" -> "noviembre"
  public static func monthName(_ period: String) -> String {
    String(monthTitle(period).split(separator: " ").first ?? "")
  }

  /// "2026-11-05" -> "5 nov"
  public static func short(_ dateString: String) -> String {
    let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
    let parts = dateString.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...12).contains(parts[1]) else { return dateString }
    return "\(parts[2]) \(months[parts[1] - 1])"
  }

  /// A moment in Mexico City time -> "20 nov, 11:42" (24-hour clock).
  public static func dayAndTime(_ date: Date) -> String {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return "\(short(string(from: date))), \(parts.hour ?? 0):\(String(format: "%02d", parts.minute ?? 0))"
  }

  /// "2026-11-20" -> "20 de noviembre de 2026"
  public static func long(_ dateString: String) -> String {
    let parts = dateString.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...12).contains(parts[1]) else { return dateString }
    return "\(parts[2]) de \(monthName(String(format: "%04d-%02d", parts[0], parts[1]))) de \(parts[0])"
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
