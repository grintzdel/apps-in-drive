public enum CacheLimit {
  public static let usualKB: [Int64] = [1, 2, 5, 10, 20].map { $0 * 1_048_576 }

  public static func choicesKB(current: Int64?) -> [Int64] {
    guard let current, !usualKB.contains(current) else { return usualKB }
    return (usualKB + [current]).sorted()
  }

  public static func argument(_ kb: Int64?) -> String {
    kb.map { "\($0)K" } ?? "none"
  }
}
