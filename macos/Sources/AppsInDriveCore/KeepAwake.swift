import Foundation
import IOKit.ps
import IOKit.pwr_mgt

public enum KeepAwake {
  public static func isNeeded(transfers: Int, onPower: Bool) -> Bool { transfers > 0 && onPower }

  public static var isOnPower: Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
    else { return true }
    return source == kIOPMACPowerKey
  }

  public static var note: String { String(localized: "Keeping this Mac awake until the transfer ends.") }
}

public final class SleepGuard {
  private var assertion: IOPMAssertionID?

  public init() {}

  deinit { hold(false, reason: "") }

  public var isHeld: Bool { assertion != nil }

  public func hold(_ on: Bool, reason: String) {
    if on, assertion == nil {
      var id = IOPMAssertionID(0)
      let result = IOPMAssertionCreateWithName(
        kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
        reason as CFString, &id)
      if result == kIOReturnSuccess { assertion = id }
    } else if !on, let id = assertion {
      IOPMAssertionRelease(id)
      assertion = nil
    }
  }
}
