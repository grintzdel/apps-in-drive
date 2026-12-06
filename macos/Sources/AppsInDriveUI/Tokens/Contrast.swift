import Foundation

public enum Contrast {
  public static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
    let la = luminance(a), lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
  }

  public static func blend(_ top: UInt32, opacity: Double, over bottom: UInt32) -> UInt32 {
    func channel(_ shift: UInt32) -> UInt32 {
      let mixed = Double((top >> shift) & 0xFF) * opacity + Double((bottom >> shift) & 0xFF) * (1 - opacity)
      return UInt32(mixed.rounded()) << shift
    }
    return channel(16) | channel(8) | channel(0)
  }

  static func luminance(_ hex: UInt32) -> Double {
    func channel(_ shift: UInt32) -> Double {
      let c = Double((hex >> shift) & 0xFF) / 255
      return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
  }
}
