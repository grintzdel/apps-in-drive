@testable import AppsInDriveCore
import Foundation
import Testing

@Suite struct DrivesPorcelainTests {
  @Test func readsEveryDriveWithItsName() {
    let drives = Porcelain.drives(
      "main\tr2\tr2:apps-in-drive\t20G\t1\tR2 personal\nwork-nas\trclone\tnas:apps\t5G\t0\t\n")
    #expect(drives.map(\.id) == ["main", "work-nas"])
    #expect(drives[0].provider == "r2")
    #expect(drives[0].location == "r2:apps-in-drive")
    #expect(drives[0].cacheMax == "20G")
    #expect(drives[0].isMounted)
    #expect(drives[0].displayName == "R2 personal")
    #expect(drives[1].name == nil)
    #expect(!drives[1].isMounted)
  }

  @Test func readsTheOlderLinesWithoutAName() {
    let drives = Porcelain.drives("main\ticloud\t/Users/me/Library/Mobile Documents/apps-in-drive\t20G\t0\n")
    #expect(drives.count == 1)
    #expect(drives[0].name == nil)
  }

  @Test func leavesOutAMainDriveThatIsNotSetUp() {
    #expect(Porcelain.drives("main\tnone\t\t20G\t0\nspare\ts3\tspare:apps\t20G\t0\t\n").map(\.id) == ["spare"])
  }

  @Test(arguments: [
    ("main", "r2", "r2:apps", "Cloudflare R2"),
    ("main", "s3", "s3:apps", "S3 storage"),
    ("main", "icloud", "/x/apps-in-drive", "iCloud Drive"),
    ("main", "rclone", "nas:apps-in-drive", "nas"),
    ("main", "rclone", "/Volumes/Backup/apps", "rclone remote"),
    ("work-nas", "rclone", "nas:apps", "work-nas"),
  ])
  func namesADriveWithoutANameAfterItsStorage(id: String, provider: String, location: String, expected: String) {
    let drive = DriveInfo(id: id, provider: provider, location: location, cacheMax: "20G", isMounted: false, name: nil)
    #expect(drive.displayName == expected)
  }

  @Test(arguments: [("icloud", "icloud"), ("rclone", "server.rack"), ("r2", "cloud"), ("s3", "cloud")])
  func showsTheProviderAsASymbol(provider: String, symbol: String) {
    let drive = DriveInfo(id: "x", provider: provider, location: "", cacheMax: "", isMounted: false, name: nil)
    #expect(drive.symbol == symbol)
  }
}

@Suite struct DriveKeysTests {
  @Test func theMainDriveKeepsTheVariablesAndAccountsOfOneDrive() {
    #expect(DriveKeys.variablePrefix(for: "main") == "APPS_IN_DRIVE")
    #expect(DriveKeys.accountPrefix(for: "main") == "")
  }

  @Test func anotherDriveUsesItsNameInUpperCaseWithUnderscores() {
    #expect(DriveKeys.variablePrefix(for: "work-r2") == "APPS_IN_DRIVE_WORK_R2")
    #expect(DriveKeys.accountPrefix(for: "work-r2") == "work-r2/")
  }

  @Test func theEnvironmentCarriesTheKeysOfEveryDrive() {
    let env = EngineEnvironment.make(
      base: [:], keys: StorageKeys(accessKeyID: "a", secretAccessKey: "b"),
      driveKeys: ["work-r2": StorageKeys(accessKeyID: "c", secretAccessKey: "d")])
    #expect(env["APPS_IN_DRIVE_ACCESS_KEY_ID"] == "a")
    #expect(env["APPS_IN_DRIVE_SECRET_ACCESS_KEY"] == "b")
    #expect(env["APPS_IN_DRIVE_WORK_R2_ACCESS_KEY_ID"] == "c")
    #expect(env["APPS_IN_DRIVE_WORK_R2_SECRET_ACCESS_KEY"] == "d")
  }
}

@Suite struct DriveScanTests {
  private func app(_ name: String, drive: String = "main", kb: Int64 = 1) -> DriveApp {
    DriveApp(
      name: name, appFile: "\(name).app", version: "1", driveKB: kb, localKB: 0, shadowKB: 0, isMounted: false,
      link: nil, launcher: nil, bundleID: nil, drive: drive)
  }

  @Test func anAppIsOnTheMainDriveByDefault() {
    #expect(app("a").drive == "main")
  }

  @Test func aListingReplacesTheAppsOfItsDriveOnly() {
    let before = [app("a"), app("b", drive: "nas"), app("c")]
    let after = DriveScan.merge(before, drive: "main", listed: [app("a", kb: 5), app("d")])
    #expect(after.map(\.name).sorted() == ["a", "b", "d"])
    #expect(after.first { $0.name == "a" }?.driveKB == 5)
    #expect(after.first { $0.name == "b" }?.drive == "nas")
  }

  @Test func listedAppsTakeTheDriveTheyWereListedFrom() {
    let after = DriveScan.merge([], drive: "nas", listed: [app("a")])
    #expect(after.map(\.drive) == ["nas"])
  }

  @Test func aDriveThatDoesNotAnswerKeepsTheAppsLastSeenOnIt() {
    let before = [app("a"), app("b", drive: "nas")]
    #expect(DriveScan.merge(before, drive: "nas", listed: nil) == before)
  }

  @Test func appsOfADriveThatIsGoneAreDropped() {
    let before = [app("a"), app("b", drive: "nas"), app("c", drive: "old")]
    #expect(DriveScan.keep(before, drives: ["main", "nas"]).map(\.name) == ["a", "b"])
  }
}

@Suite struct DriveSizesLineTests {
  private let app = DriveApp(
    name: "goland", appFile: "GoLand.app", version: "1", driveKB: 4_000_000, localKB: 1_000_000, shadowKB: 0,
    isMounted: false, link: nil, launcher: nil, bundleID: nil)

  @Test func withOneDriveItSaysOnTheDrive() {
    #expect(
      SizesLine.text(for: app, driveName: nil)
        == "\(Bytes.text(kb: 4_000_000)) on the drive · \(Bytes.text(kb: 1_000_000)) on this Mac")
  }

  @Test func withSeveralDrivesItNamesTheDrive() {
    #expect(SizesLine.text(for: app, driveName: "Work NAS").hasPrefix("\(Bytes.text(kb: 4_000_000)) on Work NAS · "))
  }

  @Test func whenTheDriveDoesNotAnswerItSaysSo() {
    #expect(
      SizesLine.text(for: app, driveName: "Work NAS", isUnreachable: true)
        == "Work NAS does not answer · \(Bytes.text(kb: 4_000_000)) · \(Bytes.text(kb: 1_000_000)) on this Mac")
  }

  @Test func whenNothingIsKeptHereItSaysNothingOnThisMac() {
    let empty = DriveApp(
      name: "goland", appFile: "GoLand.app", version: "1", driveKB: 4_000_000, localKB: 0, shadowKB: 0,
      isMounted: false, link: nil, launcher: nil, bundleID: nil)
    #expect(SizesLine.text(for: empty, driveName: nil) == "\(Bytes.text(kb: 4_000_000)) on the drive · nothing on this Mac")
  }
}

@Suite struct LibraryDriveFilterTests {
  private func item(_ name: String, drive: String?) -> LibraryApp {
    let copy = drive.map {
      DriveApp(
        name: name, appFile: "\(name).app", version: "1", driveKB: 1, localKB: 0, shadowKB: 0, isMounted: false,
        link: nil, launcher: nil, bundleID: nil, drive: $0)
    }
    return LibraryApp(name: name, installed: nil, drive: copy, place: copy == nil ? .mac : .drive)
  }

  @Test func aDriveFilterKeepsOnlyTheAppsOfThatDrive() {
    let items = [item("a", drive: "main"), item("b", drive: "nas"), item("c", drive: nil)]
    let shown = Library.visible(items, filter: .all, query: "", sort: .name, busy: [], drive: "nas")
    #expect(shown.map(\.name) == ["b"])
  }

  @Test func noDriveFilterShowsEveryApp() {
    let items = [item("a", drive: "main"), item("b", drive: "nas"), item("c", drive: nil)]
    #expect(Library.visible(items, filter: .all, query: "", sort: .name, busy: []).count == 3)
  }
}

@Suite struct TimeLimitTests {
  @Test func returnsWhatFinishesInTime() async throws {
    #expect(try await TimeLimit.run(seconds: 5) { 42 } == 42)
  }

  @Test func givesUpOnWhatTakesTooLong() async {
    await #expect(throws: TimeLimit.Exceeded.self) {
      try await TimeLimit.run(seconds: 0.05) {
        try await Task.sleep(for: .seconds(10))
        return 0
      }
    }
  }

  @Test func saysHowLongItWaited() {
    #expect(TimeLimit.Exceeded(seconds: 60).localizedDescription == "No answer after 60 seconds")
  }
}
