public enum Tone: Sendable {
  case mac, drive, verified, warning, error, neutral

  public var foreground: PaletteToken {
    switch self {
    case .mac: .mac
    case .drive: .drive
    case .verified: .verified
    case .warning: .warning
    case .error: .error
    case .neutral: .inkMuted
    }
  }

  public var ground: PaletteToken {
    switch self {
    case .mac: .macSoft
    case .drive: .driveSoft
    case .verified: .verifiedSoft
    case .warning: .warningSoft
    case .error: .errorSoft
    case .neutral: .surfaceAlt
    }
  }
}

public enum AppStatus: Int, Comparable, CaseIterable, Sendable {
  case onDrive, onMac, keptOnMac, checked, notChecked, checkFailed, stopped, inUse

  public static func < (a: AppStatus, b: AppStatus) -> Bool { a.rawValue < b.rawValue }

  public var word: String {
    switch self {
    case .onMac: String(localized: "On this Mac")
    case .keptOnMac: String(localized: "Kept on this Mac")
    case .onDrive: String(localized: "On the drive")
    case .checked: String(localized: "Checked")
    case .notChecked: String(localized: "Not checked")
    case .checkFailed: String(localized: "Check failed")
    case .stopped: String(localized: "Stopped")
    case .inUse: String(localized: "In use")
    }
  }

  public var symbol: String {
    switch self {
    case .onMac: "laptopcomputer"
    case .keptOnMac: "pin.fill"
    case .onDrive: "externaldrive"
    case .checked: "checkmark.seal.fill"
    case .notChecked: "exclamationmark.triangle.fill"
    case .checkFailed, .stopped: "xmark.octagon.fill"
    case .inUse: "circle.inset.filled"
    }
  }

  public var tone: Tone {
    switch self {
    case .onMac, .keptOnMac: .mac
    case .onDrive: .drive
    case .checked: .verified
    case .notChecked: .warning
    case .checkFailed, .stopped: .error
    case .inUse: .neutral
    }
  }
}
