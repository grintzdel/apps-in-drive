import Foundation
import Testing

@testable import AppsInDriveCore

@Suite struct DriveNameTests {
  @Test func readsTheNameOfADrive() {
    #expect(DriveSettings.parse("provider=rclone\nremote=nas:apps\nname=Work NAS\n").name == "Work NAS")
  }

  @Test func aDriveWithoutANameHasNone() {
    #expect(DriveSettings.parse("provider=rclone\nremote=nas:apps\n").name == nil)
  }

  @Test func writesTheNameOnlyWhenThereIsOne() {
    var settings = DriveSettings.parse("provider=rclone\nremote=nas:apps\n")
    #expect(!settings.serialized.contains("name="))
    settings.name = "Work\tNAS\n"
    #expect(settings.serialized.contains("\nname=Work NAS\n"))
    #expect(DriveSettings.parse(settings.serialized).name == "Work NAS")
  }
}

@Suite struct DriveIDTests {
  @Test(arguments: [("Work NAS", "work-nas"), ("R2 — perso", "r2-perso"), ("Été", "t"), ("💾", "drive")])
  func makesAnIdFromTheName(name: String, id: String) {
    #expect(DriveID.make(name: name, taken: []) == id)
  }

  @Test func neverTakesAnIdInUseOrMain() {
    #expect(DriveID.make(name: "Work NAS", taken: ["work-nas"]) == "work-nas-2")
    #expect(DriveID.make(name: "Work NAS", taken: ["work-nas", "work-nas-2"]) == "work-nas-3")
    #expect(DriveID.make(name: "Main", taken: []) == "main-2")
  }
}

@Suite struct DriveCheckTextTests {
  @Test(arguments: [
    ("ok", "Connected: read and write, 2 apps, answered in 180 ms"),
    ("readonly", "Read only: the keys cannot write"),
    ("keys", "Keys refused"),
    ("nokeys", "No keys on this Mac"),
    ("nobucket", "Bucket not found"),
    ("unreachable", "Does not answer"),
    ("offline", "This Mac is offline"),
  ])
  func saysWhatTheTestFound(kind: String, text: String) {
    #expect(CheckReport(kind: kind, milliseconds: 180, appCount: 2).summary == text)
  }

  @Test func anEmptyDriveSaysNoApps() {
    #expect(CheckReport(kind: "ok", milliseconds: 90, appCount: 0).summary == "Connected: read and write, no apps yet, answered in 90 ms")
  }

  @Test func anOtherErrorGivesTheEngineMessage() {
    #expect(CheckReport(kind: "error", detail: "rclone exited").summary == "rclone exited")
  }

  @Test func anRcloneLogLineLosesItsDateAndLevel() {
    let report = CheckReport.parse("error\t\t\t2026/12/04 14:14:27 CRITICAL: Failed to create file system for \"gone:apps\"\t\t\t\n")
    #expect(report?.detail == "Failed to create file system for \"gone:apps\"")
    #expect(CheckReport.parse("error\t\t\tKeys refused at 10:00\t\t\t\n")?.detail == "Keys refused at 10:00")
  }

  @Test func onlyOkIsAPass() {
    #expect(CheckReport(kind: "ok").passed)
    #expect(!CheckReport(kind: "readonly").passed)
  }
}

@Suite struct DriveRemovalTests {
  private func held(_ name: String, mounted: Bool = false, shadowKB: Int64 = 0) -> DriveApp {
    DriveApp(
      name: name, appFile: "\(name.capitalized).app", version: "1.0", driveKB: 1_000, localKB: 0, shadowKB: shadowKB,
      isMounted: mounted, link: nil, launcher: nil, bundleID: nil, hasFingerprint: true, keepsWholeApp: false,
      writeLock: nil, previousVersionKB: nil
    ).on("nas")
  }

  private let elsewhere = [
    DriveMoveTarget(
      drive: DriveInfo(id: "main", provider: "r2", location: "r2:apps", cacheMax: "20G", isMounted: true, name: nil), reason: nil)
  ]

  @Test func theMainDriveCannotBeRemoved() {
    #expect(DriveRemoval.blocker(id: "main") == "The main drive cannot be removed. Set up another one in its place instead.")
    #expect(DriveRemoval.blocker(id: "nas") == nil)
  }

  @Test func nothingIsPreselected() {
    #expect(
      DriveRemoval.confirmBlocker(choice: nil, apps: [held("steam")], targets: elsewhere, target: "main")
        == "Choose what happens to its apps.")
  }

  @Test func anOpenAppIsNamedWhateverTheChoice() {
    let apps = [held("steam", mounted: true), held("goland", mounted: true), held("xcode")]
    for choice in DriveRemovalChoice.allCases {
      #expect(
        DriveRemoval.confirmBlocker(choice: choice, apps: apps, targets: elsewhere, target: "main")
          == "Quit Steam and Goland first.")
    }
    #expect(
      DriveRemoval.confirmBlocker(choice: nil, apps: [held("steam", mounted: true)], targets: elsewhere, target: nil)
        == "Quit Steam first.")
  }

  @Test func movingNeedsADriveThatAnswers() {
    let apps = [held("steam")]
    #expect(DriveRemoval.confirmBlocker(choice: .move, apps: apps, targets: elsewhere, target: "main") == nil)
    #expect(DriveRemoval.confirmBlocker(choice: .move, apps: apps, targets: elsewhere, target: nil) == "Choose a drive.")
    let silent = [DriveMoveTarget(drive: elsewhere[0].drive, reason: "Does not answer")]
    #expect(DriveRemoval.confirmBlocker(choice: .move, apps: apps, targets: silent, target: nil) == "No other drive answers.")
  }

  @Test func changesMadeOnThisMacStopAMoveOrAKeepButNotADelete() {
    let apps = [held("steam", shadowKB: 12)]
    let text = "Put the changes Steam made on this Mac on the drive first, or roll them back."
    #expect(DriveRemoval.confirmBlocker(choice: .move, apps: apps, targets: elsewhere, target: "main") == text)
    #expect(DriveRemoval.confirmBlocker(choice: .keep, apps: apps, targets: elsewhere, target: nil) == text)
    #expect(DriveRemoval.confirmBlocker(choice: .delete, apps: apps, targets: elsewhere, target: nil) == nil)
  }

  @Test func eachChoiceTellsTheEngineWhatToDo() {
    #expect(DriveRemovalChoice.keep.engineArguments == ["--keep-apps"])
    #expect(DriveRemovalChoice.delete.engineArguments == ["--delete-apps"])
    #expect(DriveRemovalChoice.move.engineArguments == [])
  }

  @Test func theConfirmButtonSaysWhatHappens() {
    #expect(DriveRemovalChoice.move.confirmTitle(appCount: 2) == "Move 2 Apps and Remove")
    #expect(DriveRemovalChoice.keep.confirmTitle(appCount: 1) == "Remove Drive")
    #expect(DriveRemovalChoice.delete.confirmTitle(appCount: 1) == "Delete 1 App and Remove")
  }
}

@Suite struct NewDrivePlacesTests {
  @Test func iCloudCanOnlyBeTheMainDrive() {
    #expect(!SetupPlace.newDriveChoices.contains(.icloud))
    #expect(SetupPlace.newDriveChoices.contains(.r2))
  }
}

@Suite struct SameStorageTests {
  private func s3(_ endpoint: String, _ bucket: String) -> DriveSettings {
    DriveSettings(provider: .r2, endpoint: endpoint, region: "", bucket: bucket, remote: "", cacheMax: "20G")
  }

  private func rclone(_ remote: String) -> DriveSettings {
    DriveSettings(provider: .rclone, endpoint: "", region: "", bucket: "", remote: remote, cacheMax: "20G")
  }

  @Test func theSameBucketAtTheSameAddressIsTheSameStorage() {
    #expect(s3("https://A.r2.cloudflarestorage.com/", "apps").sameStorage(as: s3("https://a.r2.cloudflarestorage.com", "apps")))
    #expect(!s3("https://a.r2.cloudflarestorage.com", "apps").sameStorage(as: s3("https://a.r2.cloudflarestorage.com", "other")))
  }

  @Test func theSameRemoteIsTheSameStorage() {
    #expect(rclone("nas:apps/").sameStorage(as: rclone("nas:apps")))
    #expect(!rclone("nas:apps").sameStorage(as: rclone("nas:games")))
    #expect(!rclone("nas:apps").sameStorage(as: s3("https://a.r2.cloudflarestorage.com", "apps")))
  }
}
