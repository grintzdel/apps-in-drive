import Foundation

public enum CheckDate {
  public static func parse(_ text: String, timeZone: TimeZone = .current) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return formatter.date(from: text)
  }

  public static func text(_ text: String, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
    guard let date = parse(text, timeZone: timeZone) else { return text }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = timeZone
    formatter.doesRelativeDateFormatting = false
    formatter.dateStyle = .long
    formatter.timeStyle = .short
    formatter.setLocalizedDateFormatFromTemplate("dMMMMjjmm")
    return formatter.string(from: date)
  }
}
