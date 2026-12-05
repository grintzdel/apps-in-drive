import Testing
@testable import AppsInDriveCore

@Suite struct KeepAwakeTests {
  @Test func aTransferOnPowerKeepsTheMacAwake() {
    #expect(KeepAwake.isNeeded(transfers: 1, onPower: true))
  }

  @Test func onBatteryTheMacCanSleep() {
    #expect(!KeepAwake.isNeeded(transfers: 2, onPower: false))
  }

  @Test func withNothingMovingTheMacCanSleep() {
    #expect(!KeepAwake.isNeeded(transfers: 0, onPower: true))
  }

  @Test func theSleepGuardHoldsAndReleases() {
    let guardian = SleepGuard()
    guardian.hold(true, reason: "Apps in Drive test")
    #expect(guardian.isHeld)
    guardian.hold(true, reason: "Apps in Drive test")
    #expect(guardian.isHeld)
    guardian.hold(false, reason: "Apps in Drive test")
    #expect(!guardian.isHeld)
  }
}
