import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct DraftWordingTests {
  private func error(_ line: String) -> EngineError { EngineError(stderr: ["@error \(line)"], status: 1) }

  @Test func anUnknownR2AddressSaysWhereToFindTheRightOne() {
    #expect(
      R2Address.notRecognized
        == "This is not an R2 address. Paste the S3 API address from the bucket settings in Cloudflare (it ends in r2.cloudflarestorage.com), or your Account ID.")
  }

  @Test func aMissingRcloneLeavesTheCommandToItsButton() {
    #expect(
      error("setup.rclone-missing").text(app: nil)
        == "Apps in Drive needs rclone, a free tool that talks to the drive, and it is not on this Mac. Install it with Homebrew, then try again.")
    #expect(EngineMessage.actions(for: "setup.rclone-missing").first == .copyInstallCommand)
  }

  @Test func theMoveSheetSaysWhatTheEngineSaysAboutAName() {
    let goland = DriveApp(
      name: "goland", appFile: "GoLand.app", version: "1", driveKB: 1, localKB: 0, shadowKB: 0,
      isMounted: false, link: nil, launcher: nil, bundleID: "com.jetbrains.goland")
    #expect(
      InstalledApps.nameProblem("goland", driveApps: [goland]) == error("move.name-taken name=goland").text(app: "GoLand"))
    #expect(InstalledApps.nameProblem("GoLand", driveApps: []) == error("move.name-format").text(app: "GoLand"))
  }
}
