import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct StopCauseMessageTests {
  private func unexpected(_ cause: String) -> EngineError {
    EngineError(stderr: ["@error engine.unexpected step=upload\(cause)", "apps-in-drive: boom"], status: 1)
  }

  @Test func aFullMacSaysToFreeUpSpace() {
    #expect(
      unexpected(" cause=mac-full").text(app: nil)
        == "This Mac is almost out of space, so the task stopped. Free up space on this Mac, then try again.")
  }

  @Test func aFullMacIsItsOwnProblemThatOpensStorageSettings() {
    let error = unexpected(" cause=mac-full")
    #expect(error.code == "space.mac-full")
    #expect(EngineMessage.actions(for: error.code) == [.openStorageSettings, .tryAgain])
    #expect(ProblemAction.openStorageSettings.title == "Open Storage settings")
  }

  @Test func aLostNetworkSaysToConnect() {
    #expect(
      unexpected(" cause=offline").text(app: "GoLand")
        == "This Mac lost its network connection, so the task stopped. Connect to a network, then try again.")
  }

  @Test func withoutACauseItStaysUnexpected() {
    #expect(unexpected("").text(app: nil).hasPrefix("The task stopped for an unexpected reason."))
  }

  @Test func anInterruptedUploadOffersToResumeIt() {
    let error = EngineError(stderr: ["@error move.upload-interrupted name=goland"], status: 1)
    #expect(
      error.text(app: "GoLand")
        == "Moving GoLand stopped at step 3 of 4: the upload was interrupted. GoLand is unchanged on this Mac.")
  }
}

@Suite struct DriveRemovalMessageTests {
  private func error(_ line: String) -> EngineError { EngineError(stderr: ["@error \(line)"], status: 1) }

  @Test func theMainDriveStays() {
    #expect(
      error("drives.main").text(app: nil)
        == "The main drive cannot be removed. To keep the apps somewhere else, change its storage in Settings.")
  }

  @Test func anUnknownDriveAsksToRefresh() {
    #expect(error("drives.unknown id=nas").text(app: nil) == "This drive is no longer set up on this Mac.")
    #expect(EngineMessage.actions(for: "drives.unknown") == [.refreshList])
  }

  @Test func aDriveWithAppsAsksWhatToDoWithThem() {
    #expect(
      error("drives.has-apps id=nas apps=goland,lol").text(app: nil)
        == "This drive still holds apps. Move them to another drive first, or choose to keep or delete them.")
  }

  @Test func anAppThatWasNotDeletedIsNamed() {
    #expect(
      error("drives.app-not-removed id=nas name=goland").text(app: nil, names: ["goland": "GoLand"])
        == "GoLand could not be deleted from the drive, so the drive is not removed. Try again.")
    #expect(EngineMessage.actions(for: "drives.app-not-removed") == [.tryAgain])
  }
}

@Suite struct KeychainMessageTests {
  @Test(arguments: [errSecInteractionNotAllowed, -25299])
  func aRefusedSaveSaysToUnlockTheKeychainWithoutItsNumber(status: OSStatus) {
    #expect(
      KeychainError(status: status).errorDescription
        == "macOS did not let Apps in Drive save the keys in your keychain, so nothing was changed. Unlock your login keychain, then save again.")
  }

  @Test func theNumberGoesToTheDetails() {
    #expect(KeychainError(status: -25299).details.hasPrefix("keychain: could not save (-25299)"))
  }
}

@Suite struct RcloneImportMessageTests {
  private let dump = Data(
    #"{"r2":{"type":"s3","provider":"Cloudflare","access_key_id":"A","secret_access_key":"S","endpoint":"https://x.r2.cloudflarestorage.com"},"gdrive":{"type":"drive"}}"#
      .utf8)

  @Test func findsAnS3Remote() {
    guard case .found(let remote) = RcloneImport.lookup(named: "r2", inDump: dump) else {
      Issue.record("not found")
      return
    }
    #expect(remote.accessKeyID == "A")
  }

  @Test func tellsAMissingRemoteFromOneThatIsNotS3() {
    #expect(RcloneImport.lookup(named: "nope", inDump: dump) == .missing)
    #expect(RcloneImport.lookup(named: "gdrive", inDump: dump) == .notS3)
  }

  @Test func eachOutcomeSaysWhatToDo() {
    #expect(
      RcloneImportOutcome.missing.text(remote: "r2")
        == "rclone has no remote called “r2”. Enter the address and the keys here instead.")
    #expect(
      RcloneImportOutcome.notS3.text(remote: "gdrive")
        == "“gdrive” is not an S3 remote, so its keys cannot move to the keychain: its settings stay in rclone.")
    #expect(
      RcloneImportOutcome.noRclone.text(remote: "r2")
        == "rclone is not on this Mac, so there is nothing to import. Enter the address and the keys here instead.")
  }
}
