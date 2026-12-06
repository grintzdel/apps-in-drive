import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct DriveSpeedsTests {
  @Test func remembersTheLastSpeedOfEachDirectionForEachDrive() {
    var speeds = DriveSpeeds()
    speeds.remember(24_000_000, .upload, drive: "main")
    speeds.remember(18_000_000, .download, drive: "main")
    speeds.remember(30_000_000, .upload, drive: "main")
    #expect(speeds.bytesPerSecond(.upload, drive: "main") == 30_000_000)
    #expect(speeds.bytesPerSecond(.download, drive: "main") == 18_000_000)
    #expect(speeds.bytesPerSecond(.upload, drive: "nas") == nil)
  }

  @Test func aTransferThatMeasuredNothingKeepsTheLastSpeed() {
    var speeds = DriveSpeeds()
    speeds.remember(24_000_000, .upload, drive: "main")
    speeds.remember(nil, .upload, drive: "main")
    #expect(speeds.bytesPerSecond(.upload, drive: "main") == 24_000_000)
  }

  @Test func theSpeedsSurviveARestart() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("speeds-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    var speeds = DriveSpeeds()
    speeds.remember(24_000_000, .upload, drive: "main")
    try speeds.save(to: file)
    #expect(DriveSpeeds.load(from: file) == speeds)
  }

  @Test func anUnreadableFileGivesNoSpeeds() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("speeds-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("not json".utf8).write(to: file)
    #expect(DriveSpeeds.load(from: file) == DriveSpeeds())
  }
}

@Suite struct CheckTimeTests {
  @Test func aCheckOnThisMacTakesTwoSecondsForEachGigabyte() {
    #expect(CheckTime.onThisMac(bytes: 12_000_000_000) == 24)
  }

  @Test func aCheckOnTheDriveTakesOneSecondForEachGigabyteAndAHalf() {
    #expect(CheckTime.onTheDrive(bytes: 12_000_000_000) == 8)
  }

  @Test func anAppOfUnknownSizeTakesNoTimeToCheck() {
    #expect(CheckTime.onThisMac(bytes: 0) == 0)
    #expect(CheckTime.onTheDrive(bytes: 0) == 0)
  }
}

@Suite struct WholeMoveTimeLeftTests {
  let start = Date(timeIntervalSinceReferenceDate: 0)
  let size: Int64 = 12_000_000_000

  func move(uploadSpeed: Double? = 24_000_000) -> MoveProgress {
    MoveProgress(sizeBytes: size, uploadSpeed: uploadSpeed)
  }

  func copying(_ progress: inout MoveProgress) {
    progress.copied(bytes: 0, of: size, at: start)
    progress.copied(bytes: 1_200_000_000, of: size, at: start.addingTimeInterval(10))
  }

  @Test func whileItCopiesTheTimeLeftCoversTheChecksAndTheUploadFromTheDrivesLastSpeed() {
    var progress = move()
    copying(&progress)
    #expect(progress.secondsLeft == 90 + 24 + 500 + 8)
  }

  @Test func aMoveGivesNoTimeBeforeItHasMeasuredTheCopy() {
    var progress = move()
    progress.copied(bytes: 0, of: size, at: start)
    #expect(progress.secondsLeft == nil)
  }

  @Test func aMoveToADriveWithNoMeasuredUploadGivesNoTimeBeforeItsUpload() {
    var progress = move(uploadSpeed: nil)
    copying(&progress)
    progress.read("@check", at: start.addingTimeInterval(20))
    #expect(progress.secondsLeft == nil)
  }

  @Test func whileItChecksTheCopyTheTimeLeftIsTheChecksAndTheUpload() {
    var progress = move()
    copying(&progress)
    progress.read("@check", at: start.addingTimeInterval(20))
    #expect(progress.secondsLeft == 24 + 500 + 8)
  }

  @Test func anUploadUsesTheDrivesLastSpeedUntilItHasMeasuredItsOwn() {
    var progress = move()
    progress.read("@upload", at: start)
    #expect(progress.secondsLeft == 500 + 8)
    progress.read("2026/11/30 23:12:00 NOTICE:   1 GiB / 10 GiB, 10%, 0 B/s, ETA -", at: start)
    #expect(progress.secondsLeft == 403 + 8)
  }

  @Test func onceTheUploadHasMeasuredItsSpeedTheTimeLeftFollowsIt() {
    var progress = move()
    progress.read("@upload", at: start)
    progress.read("2026/11/30 23:12:00 NOTICE:   0 B / 10 MiB, 0%, 0 B/s, ETA -", at: start)
    progress.read("2026/11/30 23:12:10 NOTICE:   1 MiB / 10 MiB, 10%, 102.400 KiB/s, ETA 1m30s", at: start.addingTimeInterval(10))
    #expect(progress.secondsLeft == 90 + 8)
  }

  @Test func afterAResumeTheUploadEstimatesAgain() {
    var progress = move()
    progress.read("@upload", at: start)
    progress.read("2026/11/30 23:12:00 NOTICE:   1 GiB / 10 GiB, 10%, 0 B/s, ETA -", at: start)
    progress.restartEstimate()
    #expect(progress.secondsLeft == nil)
  }

  @Test func whileTheDriveChecksTheImageTheTimeLeftIsThatCheck() {
    var progress = move()
    progress.read("@verify", at: start)
    #expect(progress.secondsLeft == 8)
  }
}

@Suite struct WholeLaunchTimeLeftTests {
  let start = Date(timeIntervalSinceReferenceDate: 0)

  var download: DownloadProgress {
    var download = DownloadProgress()
    download.record(done: 0, total: 10_000_000_000, at: start)
    download.record(done: 1_000_000_000, total: 10_000_000_000, at: start.addingTimeInterval(60))
    return download
  }

  @Test func aFirstLaunchAddsTheTimeMacOSTakesToCheckTheApp() {
    #expect(LaunchActivity.secondsLeft(download: download, label: "First launch on this Mac") == 540 + 20)
  }

  @Test func anotherLaunchCountsOnlyItsDownload() {
    #expect(LaunchActivity.secondsLeft(download: download, label: "Prefetching startup bands") == 540)
  }

  @Test func aLaunchGivesNoTimeBeforeItHasMeasuredItsDownload() {
    #expect(LaunchActivity.secondsLeft(download: nil, label: "First launch on this Mac") == nil)
    #expect(LaunchActivity.secondsLeft(download: DownloadProgress(), label: "First launch on this Mac") == nil)
  }
}

@Suite struct WholeTaskMenuBarTests {
  @Test func theMenuBarGivesTheTimeLeftOfTheWholeMove() {
    var progress = MoveProgress(sizeBytes: 12_000_000_000, uploadSpeed: 24_000_000)
    progress.read("@check")
    let task = MenuBarTask.moving(key: "move:xcode", app: "Xcode", progress: progress)
    #expect(task.secondsLeft == 532)
    #expect(task.subtitle == "Step 2 of 4 · \(TimeLeft.text(seconds: 532))")
  }

  @Test func theMenuBarGivesTheTimeLeftOfTheWholeFirstLaunch() {
    var download = DownloadProgress()
    let start = Date(timeIntervalSinceReferenceDate: 0)
    download.record(done: 0, total: 10_000_000_000, at: start)
    download.record(done: 1_000_000_000, total: 10_000_000_000, at: start.addingTimeInterval(60))
    let task = MenuBarTask.opening(key: "goland", app: "GoLand", label: "First launch on this Mac", download: download)
    #expect(task.secondsLeft == 560)
    #expect(task.subtitle == "Step 1 of 2 · 10% · \(TimeLeft.text(seconds: 560))")
  }
}
