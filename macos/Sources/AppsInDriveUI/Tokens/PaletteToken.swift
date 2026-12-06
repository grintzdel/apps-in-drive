import AppKit
import SwiftUI

public enum PaletteToken: String, CaseIterable, Sendable {
  case surface, surfaceAlt, line, ink, inkMuted, link
  case mac, macSoft, drive, driveSoft, verified, verifiedSoft, warning, warningSoft, error, errorSoft
  case progress, progressSoft

  public var light: UInt32 {
    switch self {
    case .surface: 0xFFFFFF
    case .surfaceAlt, .progressSoft: 0xF4F5F5
    case .line: 0xE6E6E6
    case .ink: 0x262626
    case .inkMuted: 0x5E5E5E
    case .link, .progress: 0x0068DA
    case .mac: 0x3D4450
    case .macSoft: 0xE4E5E6
    case .drive: 0x6A4BD6
    case .driveSoft: 0xEAE6F9
    case .verified: 0x006F66
    case .verifiedSoft: 0xDBEBEA
    case .warning: 0x975300
    case .warningSoft: 0xF0E7DB
    case .error: 0xB52F1A
    case .errorSoft: 0xF5E2DF
    }
  }

  public var dark: UInt32 {
    switch self {
    case .surface: 0x1E1E1E
    case .surfaceAlt, .progressSoft: 0x2A2A2A
    case .line: 0x343434
    case .ink: 0xDDDDDD
    case .inkMuted: 0xA8A8A8
    case .link, .progress: 0x419CFF
    case .mac: 0xC9D0D8
    case .macSoft: 0x363738
    case .drive: 0xB19DFF
    case .driveSoft: 0x33303E
    case .verified: 0x3FCBB8
    case .verifiedSoft: 0x233634
    case .warning: 0xF0AA3C
    case .warningSoft: 0x3B3222
    case .error: 0xFF8A73
    case .errorSoft: 0x3E2D2A
    }
  }

  public var highContrastLight: UInt32 {
    switch self {
    case .inkMuted: 0x4A4A4A
    case .drive: 0x5038A0
    case .verified: 0x00554F
    case .warning: 0x733F00
    case .error: 0x8B2414
    default: light
    }
  }

  public var highContrastDark: UInt32 {
    switch self {
    case .inkMuted: 0xC7C7C7
    case .drive: 0xC4B6FF
    case .verified: 0x5CD3C3
    case .warning: 0xF2B759
    case .error: 0xFFA897
    default: dark
    }
  }

  public func value(dark: Bool, highContrast: Bool = false) -> UInt32 {
    switch (dark, highContrast) {
    case (false, false): light
    case (true, false): self.dark
    case (false, true): highContrastLight
    case (true, true): highContrastDark
    }
  }

  public var color: Color { Self.colors[self] ?? made }

  private static let colors = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.made) })

  private var made: Color {
    switch self {
    case .surface: Color(nsColor: .controlBackgroundColor)
    case .surfaceAlt, .progressSoft: Color(nsColor: NSColor.alternatingContentBackgroundColors.last ?? .controlBackgroundColor)
    case .line: Color(nsColor: .separatorColor)
    case .ink: Color(nsColor: .labelColor)
    case .link, .progress: Color(nsColor: .linkColor)
    default: Color(nsColor: dynamic)
    }
  }

  private var dynamic: NSColor {
    let token = self
    return NSColor(name: nil) { appearance in
      let match = appearance.bestMatch(from: [
        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
      ])
      let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
      let isHigh = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
      return NSColor(hex: token.value(dark: isDark, highContrast: isHigh))
    }
  }
}

public enum Palette {
  public static let surface = PaletteToken.surface.color
  public static let surfaceAlt = PaletteToken.surfaceAlt.color
  public static let line = PaletteToken.line.color
  public static let ink = PaletteToken.ink.color
  public static let inkMuted = PaletteToken.inkMuted.color
  public static let link = PaletteToken.link.color
  public static let mac = PaletteToken.mac.color
  public static let macSoft = PaletteToken.macSoft.color
  public static let drive = PaletteToken.drive.color
  public static let driveSoft = PaletteToken.driveSoft.color
  public static let verified = PaletteToken.verified.color
  public static let verifiedSoft = PaletteToken.verifiedSoft.color
  public static let warning = PaletteToken.warning.color
  public static let warningSoft = PaletteToken.warningSoft.color
  public static let error = PaletteToken.error.color
  public static let errorSoft = PaletteToken.errorSoft.color
  public static let progress = PaletteToken.progress.color
  public static let progressSoft = PaletteToken.progressSoft.color
}

extension NSColor {
  convenience init(hex: UInt32) {
    self.init(
      srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }
}
