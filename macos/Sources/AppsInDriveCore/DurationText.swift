import Foundation

public enum DurationText {
  public typealias Unit = Duration.UnitsFormatStyle.Unit

  public static func short(seconds: Double, _ allowed: Set<Unit>, fraction: Int = 0, locale: Locale = .current) -> String {
    format(seconds, allowed, .abbreviated, fraction, locale)
  }

  public static func long(seconds: Double, _ allowed: Set<Unit>, locale: Locale = .current) -> String {
    format(seconds, allowed, .wide, 0, locale)
  }

  private static func format(
    _ seconds: Double, _ allowed: Set<Unit>, _ width: Duration.UnitsFormatStyle.UnitWidth, _ fraction: Int, _ locale: Locale
  ) -> String {
    let part: Duration.UnitsFormatStyle.FractionalPartDisplayStrategy =
      fraction == 0 ? .hide(rounded: .toNearestOrAwayFromZero) : .show(length: fraction, rounded: .toNearestOrAwayFromZero)
    return Duration.milliseconds(Int64((seconds * 1000).rounded()))
      .formatted(.units(allowed: allowed, width: width, maximumUnitCount: 2, fractionalPart: part).locale(locale))
  }
}
