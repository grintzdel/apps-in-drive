import Foundation

public enum Bytes {
  public static func text(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
  }

  public static func text(kb: Int64) -> String { text(kb * 1024) }
}
