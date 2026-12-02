public enum LocalChanges {
  public static let updateSizeKB: Int64 = 262_144

  public static func looksLikeAnUpdate(shadowKB: Int64, isMounted: Bool) -> Bool {
    !isMounted && shadowKB >= updateSizeKB
  }

  public static func canKeep(shadowKB: Int64, isMounted: Bool) -> Bool {
    !isMounted && shadowKB > 0
  }
}
