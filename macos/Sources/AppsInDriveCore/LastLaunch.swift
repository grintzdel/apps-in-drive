import Foundation

public enum LastLaunch {
  public static func text(seconds: Double, locale: Locale = .current) -> String {
    if seconds < 10 {
      return "\(seconds.formatted(.number.precision(.fractionLength(1)).locale(locale))) s"
    }
    let whole = Int(seconds.rounded())
    if whole < 60 { return "\(whole) s" }
    return "\(whole / 60) min \(whole % 60) s"
  }
}
