import AppsInDriveCore
import Foundation
import Testing
@testable import AppsInDriveUI

@Suite struct AppRowModelTests {
  func app(
    mounted: Bool = false, keepsWhole: Bool = false, lastCheck: String? = nil, failedCheck: String? = nil,
    version: String = "2026.3"
  ) -> DriveApp {
    DriveApp(
      name: "goland", appFile: "GoLand.app", version: version, driveKB: 4_000_000, localKB: 1_000, shadowKB: 0,
      isMounted: mounted, link: nil, launcher: nil, bundleID: nil, lastCheck: lastCheck, keepsWholeApp: keepsWhole,
      failedCheck: failedCheck)
  }

  @Test func namesTheAppAndItsVersion() {
    #expect(AppRowModel.label(name: "GoLand", version: "2026.3") == "GoLand, version 2026.3")
    #expect(AppRowModel.label(name: "GoLand", version: "") == "GoLand")
  }

  @Test func showsWhereTheAppIsThenWhatIsTrueOfIt() {
    let badges = AppRowModel.badges(
      for: app(mounted: true, keepsWhole: true, lastCheck: "2026-12-02T10:00:00"), hasOriginal: false, isOpening: false)
    #expect(badges.map(\.word) == ["On the drive", "Kept on this Mac", "Checked", "In use"])
  }

  @Test func anAppOnBothSaysSo() {
    let badges = AppRowModel.badges(for: app(), hasOriginal: true, isOpening: false)
    #expect(badges.map(\.word) == ["On both"])
    #expect(badges.first?.tone == .drive)
  }

  @Test func aFailedCheckWinsOverAnEarlierGoodOne() {
    let badges = AppRowModel.badges(
      for: app(lastCheck: "2026-12-01T10:00:00", failedCheck: "2026-12-02T10:00:00"), hasOriginal: false,
      isOpening: false)
    #expect(badges.map(\.word) == ["On the drive", "Check failed"])
  }

  @Test func anAppStillOpeningIsNotInUseYet() {
    let badges = AppRowModel.badges(for: app(mounted: true), hasOriginal: false, isOpening: true)
    #expect(!badges.map(\.word).contains("In use"))
  }

  @Test func readsTheProblemFirstThenTheStatesThenTheLines() {
    let value = AppRowModel.value(
      attention: "Check of GoLand failed", words: ["On the drive", "Check failed"],
      lines: ["4 GB on the drive · 1 MB on this Mac", ""])
    #expect(value == "Check of GoLand failed. On the drive, Check failed. 4 GB on the drive, 1 MB on this Mac")
  }

  @Test func leavesOutWhatIsMissing() {
    #expect(AppRowModel.value(attention: nil, words: ["On this Mac"], lines: []) == "On this Mac")
  }
}

@Suite struct ProgressSpeechTests {
  @Test func aMoveReadsItsStepAndNumbersWithoutSeparators() {
    var progress = MoveProgress()
    progress.read("@upload", at: Date(timeIntervalSince1970: 0))
    progress.read(
      "2026/12/04 03:00:00 NOTICE: Transferred:   1 GiB / 4 GiB, 25%, 10 MiB/s, ETA 5m",
      at: Date(timeIntervalSince1970: 10))
    let model = StepProgressModel(progress: progress, appName: "GoLand")
    #expect(model.spokenValue.hasPrefix("Step 3 of 4, Uploading to the drive, \(Bytes.text(1 << 30)) of "))
    #expect(!model.spokenValue.contains("·"))
  }
}
