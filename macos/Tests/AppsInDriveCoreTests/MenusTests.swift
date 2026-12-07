import Foundation
import Testing
@testable import AppsInDriveCore

func menuApp(
  _ name: String, mounted: Bool = false, fingerprint: Bool = true, shadowKB: Int64 = 0, launcher: String? = nil,
  previousKB: Int64? = nil, keepsWhole: Bool = false, failedCheck: String? = nil, lock: WriteLock? = nil,
  lastUsed: Date? = nil
) -> DriveApp {
  DriveApp(
    name: name.lowercased().replacingOccurrences(of: " ", with: "-"), appFile: "\(name).app", version: "1.0",
    driveKB: 4_000_000, localKB: 1_000, shadowKB: shadowKB, isMounted: mounted, link: nil, launcher: launcher,
    bundleID: "com.example.\(name.lowercased())", hasFingerprint: fingerprint, keepsWholeApp: keepsWhole,
    writeLock: lock, previousVersionKB: previousKB, failedCheck: failedCheck, lastUsed: lastUsed)
}

func installedApp(_ name: String) -> InstalledApp {
  InstalledApp(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: nil, version: "1.0")
}

@Suite struct AppMenuTests {
  func titles(_ sections: [[AppMenuItem]]) -> [[String]] { sections.map { $0.map(\.title) } }
  func item(_ sections: [[AppMenuItem]], _ action: AppAction) -> AppMenuItem? {
    sections.joined().first { $0.action == action }
  }

  @Test func withNothingSelectedEveryItemIsDisabled() {
    let sections = AppMenu.sections(for: nil, isBusy: false, moveBlocker: nil)
    #expect(titles(sections) == [["Open", "Show Info"]])
    #expect(sections.joined().allSatisfy { !$0.isEnabled })
  }

  @Test func anAppOnTheDriveGetsTheRowActionsInTheRowOrder() {
    let app = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand"), place: .drive)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil)
    #expect(
      titles(sections) == [
        ["Open GoLand", "Show Info"],
        [
          "Check the Image", "Full Check…", "Update…", "Put This Mac's Changes on the Drive…", "Eject",
          "Free Up Space on This Mac", "Keep the Whole App on This Mac",
        ],
        ["Choose the App That Opens It…"],
        ["Move App to Drive…", "Uninstall from This Mac…"],
      ])
    #expect(item(sections, .launch)?.isEnabled == true)
    #expect(item(sections, .eject)?.isEnabled == false)
    #expect(item(sections, .moveToDrive)?.isEnabled == false)
    #expect(item(sections, .uninstall)?.isEnabled == false)
    #expect(item(sections, .keepChanges)?.isEnabled == false)
    #expect(item(sections, .keepWhole)?.isOn == false)
  }

  @Test func anAppWithoutChecksumsOnlyOffersTheFullCheck() {
    let app = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand", fingerprint: false), place: .drive)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil)
    #expect(item(sections, .check) == nil)
    #expect(item(sections, .fullCheck)?.isEnabled == true)
  }

  @Test func anOpenAppSaysWhyItsChecksAndSpaceWait() {
    let app = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand", mounted: true), place: .drive)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil)
    #expect(item(sections, .eject)?.isEnabled == true)
    #expect(item(sections, .freeUpSpace)?.title == "Free Up Space (Quit GoLand First)")
    #expect(item(sections, .freeUpSpace)?.isEnabled == false)
    #expect(item(sections, .fullCheck)?.title == "Full Check… (Quit GoLand First)")
    #expect(item(sections, .check)?.title == "Check the Image (Quit GoLand First)")
    #expect(item(sections, .check)?.isEnabled == false)
  }

  @Test func anAppOpenFromItsImageCannotBeEjected() {
    let app = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand", mounted: true), place: .drive)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil, runsFromImage: true)
    #expect(item(sections, .eject)?.title == "Eject (GoLand Is Open)")
    #expect(item(sections, .eject)?.isEnabled == false)
  }

  @Test func onlyAnAppRunningInsideTheMountPointRunsFromTheImage() {
    let mount = "/Users/me/Library/Application Support/apps-in-drive/mnt/goland"
    #expect(AppMenu.runsFromImage(bundlePaths: ["\(mount)/GoLand.app"], mountPoint: mount))
    #expect(!AppMenu.runsFromImage(bundlePaths: ["/Applications/GoLand.app"], mountPoint: mount))
    #expect(!AppMenu.runsFromImage(bundlePaths: ["\(mount)-2/GoLand.app"], mountPoint: mount))
  }

  @Test func aBusyAppKeepsOnlyShowInfo() {
    let app = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand"), place: .drive)
    let enabled = AppMenu.sections(for: app, isBusy: true, moveBlocker: nil).joined().filter(\.isEnabled).map(\.action)
    #expect(enabled == [.showInfo])
  }

  @Test func rollbackAndOpenDirectlyShowOnlyWhenTheyApply() {
    let app = LibraryApp(
      name: "League of Legends", installed: nil,
      drive: menuApp("League of Legends", shadowKB: 2_000_000, launcher: "/Applications/Riot Client.app", previousKB: 1),
      place: .drive)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil)
    #expect(item(sections, .rollback)?.title == "Roll Back to Previous Version…")
    #expect(item(sections, .openDirectly)?.title == "Open It Directly")
    #expect(item(sections, .keepChanges)?.isEnabled == true)
  }

  @Test func anAppOnBothCanBeUninstalledFromThisMac() {
    let app = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: menuApp("GoLand"), place: .both)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil)
    #expect(item(sections, .uninstall)?.isEnabled == true)
    #expect(item(sections, .showInFinder)?.isEnabled == true)
  }

  @Test func anAppOnThisMacOnlyCanBeMovedUnlessSomethingBlocksIt() {
    let app = LibraryApp(name: "Xcode", installed: installedApp("Xcode"), drive: nil, place: .mac)
    let sections = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil)
    #expect(titles(sections) == [["Open Xcode", "Show Info"], ["Move App to Drive…", "Show in Finder"]])
    #expect(item(sections, .launch)?.isEnabled == true)
    #expect(item(sections, .showInfo)?.isEnabled == false)
    #expect(item(sections, .moveToDrive)?.isEnabled == true)
    let blocked = AppMenu.sections(for: app, isBusy: false, moveBlocker: "Set up the drive first.")
    #expect(item(blocked, .moveToDrive)?.isEnabled == false)
  }

  @Test func aMovingAppCanOnlyBeShownInFinder() {
    let app = LibraryApp(name: "Xcode", installed: installedApp("Xcode"), drive: nil, place: .moving)
    let enabled = AppMenu.sections(for: app, isBusy: false, moveBlocker: nil).joined().filter(\.isEnabled)
    #expect(enabled.map(\.action) == [.showInFinder])
  }

  @Test func aFullCheckCanBeForcedOnAnAppWithChecksums() {
    let app = menuApp("GoLand")
    #expect(VerifyArguments.make(for: app, installedCopy: nil) == ["verify", "goland"])
    #expect(VerifyArguments.make(for: app, installedCopy: nil, deep: true) == ["verify", "goland", "--deep"])
  }
}

@Suite struct AppAttentionTests {
  @Test func namesWhatNeedsAttention() {
    #expect(AppAttention.title(for: menuApp("GoLand", failedCheck: "2026-12-02")) == "Check of GoLand failed")
    #expect(
      AppAttention.title(for: menuApp("GoLand", lock: WriteLock(holder: "Studio", since: "09:00", state: .abandoned)))
        == "Studio left GoLand locked")
    #expect(
      AppAttention.title(for: menuApp("League of Legends", shadowKB: 2_300_000))
        == "League of Legends changed \(Bytes.text(kb: 2_300_000)) on this Mac")
    #expect(AppAttention.title(for: menuApp("GoLand")) == nil)
  }

  @Test func theLibraryAttentionFilterAgrees() {
    let app = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand", failedCheck: "x"), place: .drive)
    #expect(app.needsAttention)
  }
}

@Suite struct MenuBarMenuTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  func make(
    _ apps: [DriveApp], tasks: [MenuBarTask] = [], failure: FinishedTask? = nil, noDrive: Bool = false,
    unreachable: Bool = false
  ) -> MenuBarMenu {
    MenuBarMenu.make(apps: apps, tasks: tasks, unseenFailure: failure, hasNoDrive: noDrive, isUnreachable: unreachable)
  }

  @Test func saysWhenThereIsNoDriveOrItDoesNotAnswerOrItIsEmpty() {
    #expect(make([], noDrive: true).state == .noDrive)
    #expect(make([menuApp("GoLand")], unreachable: true).state == .unreachable)
    #expect(make([]).state == .noApps)
    #expect(make([menuApp("GoLand")]).state == .apps)
  }

  @Test func launchesTheMostRecentlyUsedFirstThenTheOthersByName() {
    let apps = [
      menuApp("Blender"), menuApp("GoLand", lastUsed: now), menuApp("Steam", lastUsed: now.addingTimeInterval(-60)),
      menuApp("Affinity"),
    ]
    #expect(make(apps).launch.map(\.displayName) == ["GoLand", "Steam", "Affinity", "Blender"])
    #expect(make(apps).allApps.isEmpty)
  }

  @Test func whenTheDriveDoesNotAnswerOnlyAppsKeptWholeCanLaunch() {
    let menu = make([menuApp("Final Cut Pro", keepsWhole: true), menuApp("GoLand")], unreachable: true)
    #expect(menu.launch.map(\.displayName) == ["Final Cut Pro"])
  }

  @Test func appsOnADriveThatDoesNotAnswerCannotLaunchFromTheMenuBar() {
    let apps = [menuApp("GoLand"), menuApp("Steam").on("nas")]
    let menu = MenuBarMenu.make(
      apps: apps, tasks: [], unseenFailure: nil, hasNoDrive: false, isUnreachable: false, unreachableDrives: ["nas"])
    #expect(menu.launch.map(\.displayName) == ["GoLand"])
    #expect(menu.state == .apps)
  }

  @Test func showsEightAppsThenAllOfThemInASubmenu() {
    let apps = (1...10).map { menuApp("App \($0)") }
    let menu = make(apps)
    #expect(menu.launch.count == 8)
    #expect(menu.allApps.count == 10)
  }

  @Test func aTaskThatNeedsYouComesFirstInNeedsAttention() {
    let failure = FinishedTask(
      appName: "Xcode", title: "Moving Xcode stopped", text: "", outcome: .failed, endedAt: now, seconds: 60)
    let menu = MenuBarMenu.make(
      apps: [menuApp("League of Legends")], tasks: [], unseenFailure: failure, hasNoDrive: false, isUnreachable: false,
      needsYou: [MenuBarAlert(title: "Quit Riot Client so League of Legends can finish", rowID: "drive:league-of-legends")])
    #expect(menu.attention.map(\.title) == ["Quit Riot Client so League of Legends can finish", "Moving Xcode stopped"])
    #expect(menu.icon == .attention)
  }

  @Test func appsOpenFromTheDriveAreInUseNotInLaunch() {
    let menu = make([menuApp("League of Legends", mounted: true), menuApp("GoLand")])
    #expect(menu.inUse.map(\.displayName) == ["League of Legends"])
    #expect(menu.launch.map(\.displayName) == ["GoLand"])
    #expect(menu.icon == .inUse)
  }

  @Test func aBusyAppStaysInLaunchWithItsTask() {
    let task = MenuBarTask(key: "steam", title: "Checking Steam on the drive", subtitle: nil, fraction: nil, secondsLeft: nil)
    let menu = make([menuApp("Steam")], tasks: [task])
    #expect(menu.launch.map(\.displayName) == ["Steam"])
    #expect(menu.busy["steam"] == "Checking Steam on the drive")
    #expect(menu.inProgress == [task])
  }

  @Test func listsWhatNeedsAttentionAndChangesTheIcon() {
    let failure = FinishedTask(
      appName: "Xcode", title: "Moving Xcode stopped", text: "", outcome: .failed, endedAt: now, seconds: 60)
    let menu = make([menuApp("GoLand", failedCheck: "2026-12-02"), menuApp("Steam")], failure: failure)
    #expect(menu.attention.map(\.title) == ["Moving Xcode stopped", "Check of GoLand failed"])
    #expect(menu.attention.map(\.rowID) == [nil, "drive:goland"])
    #expect(menu.attention.map(\.driveName) == [nil, "goland"])
    #expect(menu.icon == .attention)
    #expect(make([menuApp("GoLand")], unreachable: true).icon == .attention)
    #expect(make([menuApp("GoLand")]).icon == .idle)
  }

  @Test func aFailedTaskOfAnAppOpensItsRow() {
    let failure = FinishedTask(
      appName: "GoLand", appID: "goland", title: "Checking GoLand stopped", text: "", outcome: .failed, endedAt: now,
      seconds: 60)
    #expect(make([menuApp("GoLand")], failure: failure).attention.map(\.rowID) == ["drive:goland"])
  }

  @Test func listsTheProblemsShownInRowsOnce() {
    let failure = FinishedTask(
      appName: "GoLand", appID: "goland", title: "Checking GoLand stopped", text: "", outcome: .failed, endedAt: now,
      seconds: 60)
    let menu = MenuBarMenu.make(
      apps: [menuApp("GoLand"), menuApp("League of Legends")], tasks: [], unseenFailure: failure, hasNoDrive: false,
      isUnreachable: false,
      problemRows: ["drive:goland", "mac:/Applications/Xcode.app", "drive:league-of-legends"])
    #expect(
      menu.attention.map(\.title) == [
        "Checking GoLand stopped", "League of Legends needs attention", "Xcode needs attention",
      ])
    #expect(menu.attention.map(\.rowID) == ["drive:goland", "drive:league-of-legends", "mac:/Applications/Xcode.app"])
    #expect(menu.attention.map(\.driveName) == ["goland", "league-of-legends", nil])
    #expect(menu.icon == .attention)
  }

  @Test func showsThePercentOfTheLongestTask() {
    let short = MenuBarTask(key: "a", title: "A", subtitle: nil, fraction: 0.9, secondsLeft: 30)
    let long = MenuBarTask(key: "b", title: "B", subtitle: nil, fraction: 0.42, secondsLeft: 360)
    #expect(make([menuApp("GoLand")], tasks: [short, long]).percent == 42)
    let unknown = MenuBarTask(key: "c", title: "C", subtitle: nil, fraction: nil, secondsLeft: nil)
    #expect(make([menuApp("GoLand")], tasks: [unknown]).percent == nil)
  }
}

@Suite struct MenuBarTaskTests {
  @Test func describesAMove() {
    var progress = MoveProgress()
    progress.read("@upload")
    let task = MenuBarTask.moving(key: "move:xcode", app: "Xcode", progress: progress)
    #expect(task.title == "Moving Xcode to the drive")
    #expect(task.subtitle == "Step 3 of 4")
  }

  @Test func describesAFirstLaunchWithItsDownload() {
    var download = DownloadProgress()
    let start = Date(timeIntervalSince1970: 0)
    download.record(done: 0, total: 12_800_000_000, at: start)
    download.record(done: 1_900_000_000, total: 12_800_000_000, at: start.addingTimeInterval(60))
    let task = MenuBarTask.opening(key: "goland", app: "GoLand", label: "First launch on this Mac", download: download)
    #expect(task.title == "First launch of GoLand")
    #expect(task.subtitle?.hasPrefix("Step 1 of 2 · 14% · ") == true)
    #expect(task.fraction == download.fraction)
  }

  @Test func aFirstLaunchSaysWhenMacOSChecksTheApp() {
    var download = DownloadProgress()
    download.record(done: 1000, total: 1000)
    let task = MenuBarTask.opening(key: "goland", app: "GoLand", label: "First launch on this Mac", download: download)
    #expect(task.subtitle == "Step 2 of 2 · macOS checks the app and opens it")
  }

  @Test func anotherLaunchGivesItsSizesAndTimeLeft() {
    var download = DownloadProgress()
    download.record(done: 100_000_000, total: 300_000_000)
    let task = MenuBarTask.opening(key: "goland", app: "GoLand", label: "Prefetching startup bands", download: download)
    #expect(task.subtitle?.hasPrefix("\(Bytes.text(100_000_000)) of \(Bytes.text(300_000_000)) · ") == true)
  }

  @Test func describesOtherTasksByTheirLabel() {
    let task = MenuBarTask.working(key: "goland", label: "Checking GoLand on the drive…")
    #expect(task.title == "Checking GoLand on the drive")
    #expect(task.subtitle == nil)
  }

  @Test func aFullCheckOrAnUpdateThatDownloadsGivesItsPercentToTheMenuBar() {
    var download = DownloadProgress()
    download.record(done: 100_000_000, total: 400_000_000)
    let task = MenuBarTask.working(key: "goland", label: "Checking GoLand…", download: download)
    #expect(task.fraction == 0.25)
    #expect(task.subtitle?.hasPrefix("\(Bytes.text(100_000_000)) of \(Bytes.text(400_000_000))") == true)
    let menu = MenuBarMenu.make(
      apps: [menuApp("GoLand")], tasks: [task], unseenFailure: nil, hasNoDrive: false, isUnreachable: false)
    #expect(menu.percent == 25)
  }
}

@Suite struct DiagnosticsTests {
  @Test func removesBucketsAccountIDsAndKeys() {
    let line =
      "ERROR : r2:my-bucket: dial tcp: lookup 3f2a9c1e5b7d4a0f8e6c2b1a9d8e7f60.r2.cloudflarestorage.com: no such host AKIAABCDEFGHIJKLMNOP"
    let clean = Diagnostics.redact(line, secrets: ["my-bucket", ""])
    #expect(!clean.contains("my-bucket"))
    #expect(!clean.contains("3f2a9c1e5b7d4a0f8e6c2b1a9d8e7f60"))
    #expect(!clean.contains("AKIAABCDEFGHIJKLMNOP"))
    #expect(clean.contains("no such host"))
  }

  @Test func keepsTheLastFiftyLogLines() {
    let lines = (1...80).map { "line \($0)" }
    let text = Diagnostics.text(
      appVersion: "1.0 (7)", system: "macOS 26.2", provider: "Cloudflare R2", appCount: 3, log: lines, secrets: [])
    #expect(text.hasPrefix("Apps in Drive 1.0 (7)\nmacOS 26.2\nDrive: Cloudflare R2, 3 apps\n"))
    #expect(text.contains("line 31\n"))
    #expect(!text.contains("line 30\n"))
    #expect(text.hasSuffix("line 80"))
  }
}

@Suite struct DiagnosticsSourcesTests {
  @Test func removesTheRemoteAndBucketOfEveryRcloneDrive() {
    let secrets = Diagnostics.secrets(driveLocations: ["aid-main:games", "work-r2:tools/mac", "/Users/me/Drive"])
    #expect(Set(secrets) == ["aid-main", "games", "work-r2", "tools", "mac"])
  }

  @Test func addsTheEngineLinesOfRecentFailures() {
    let failed = FinishedTask(
      appName: "GoLand", title: "Moving GoLand stopped", text: "", outcome: .failed,
      endedAt: Date(timeIntervalSince1970: 1_800_000_000), seconds: 40,
      details: "move.upload-interrupted\napps-in-drive: upload to games failed")
    let done = FinishedTask(
      appName: "Xcode", title: "Xcode is on the drive", text: "", outcome: .done, endedAt: .now, seconds: 90,
      details: "should not show")
    let text = Diagnostics.text(
      appVersion: "1.0 (7)", system: "macOS 26.2", provider: "Cloudflare R2", appCount: 3, log: ["rclone line"],
      failures: [failed, done], secrets: ["games"])
    #expect(text.contains("Moving GoLand stopped\nmove.upload-interrupted\napps-in-drive: upload to ‹removed› failed"))
    #expect(!text.contains("should not show"))
    #expect(text.hasSuffix("rclone line"))
  }

  @Test func keepsTheLastFiftyEngineLines() {
    let failures = (1...30).map { n in
      FinishedTask(
        appName: "A\(n)", title: "Task \(n) stopped", text: "", outcome: .failed,
        endedAt: Date(timeIntervalSince1970: Double(1_800_000_000 - n)), seconds: 1, details: "code.\(n)\nline of \(n)")
    }
    let text = Diagnostics.text(
      appVersion: "1", system: "macOS", provider: "R2", appCount: 1, log: [], failures: failures, secrets: [])
    #expect(text.contains("Task 1 stopped\ncode.1\nline of 1"))
    #expect(text.contains("Task 16 stopped"))
    #expect(!text.contains("Task 17 stopped"))
  }
}

@Suite struct RowButtonTests {
  func checked(_ name: String, failed: Bool = false, fingerprint: Bool = true) -> DriveApp {
    let app = menuApp(name, fingerprint: fingerprint, failedCheck: failed ? "2026-12-01T10:00:00" : nil)
    return DriveApp(
      name: app.name, appFile: app.appFile, version: app.version, driveKB: app.driveKB, localKB: app.localKB,
      shadowKB: 0, isMounted: false, link: nil, launcher: nil, bundleID: app.bundleID, lastCheck: "2026-12-02T10:00:00",
      hasFingerprint: fingerprint, failedCheck: app.failedCheck)
  }

  @Test func anAppOnlyOnThisMacMovesToTheDrive() {
    let item = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: nil, place: .mac)
    let button = RowButton.for(item)
    #expect(button?.action == .moveToDrive)
    #expect(button?.title == "Move to the drive…")
    #expect(button?.spokenTitle == "Move GoLand to the drive")
  }

  @Test func anAppOnlyOnTheDriveOpens() {
    let item = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand"), place: .drive)
    #expect(RowButton.for(item)?.action == .launch)
    #expect(RowButton.for(item)?.title == "Open")
    #expect(RowButton.for(item)?.spokenTitle == "Open GoLand")
  }

  @Test func aCopyNotCheckedYetIsCheckedFirst() {
    let item = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: menuApp("GoLand"), place: .both)
    #expect(RowButton.for(item)?.action == .check)
    #expect(RowButton.for(item)?.title == "Check the copy")
    #expect(RowButton.for(item)?.spokenTitle == "Check the copy of GoLand")
    let noSums = LibraryApp(
      name: "GoLand", installed: installedApp("GoLand"), drive: menuApp("GoLand", fingerprint: false), place: .both)
    #expect(RowButton.for(noSums)?.action == .fullCheck)
  }

  @Test func aCheckedCopyLetsTheOriginalGo() {
    let item = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: checked("GoLand"), place: .both)
    #expect(RowButton.for(item)?.action == .uninstall)
    #expect(RowButton.for(item)?.title == "Remove the original…")
    #expect(RowButton.for(item)?.spokenTitle == "Remove the original of GoLand")
  }

  @Test func aFailedCheckAsksForAnotherCheck() {
    let item = LibraryApp(
      name: "GoLand", installed: installedApp("GoLand"), drive: checked("GoLand", failed: true), place: .both)
    #expect(RowButton.for(item)?.action == .check)
  }

  @Test func aMovingAppHasNoButton() {
    let item = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: nil, place: .moving)
    #expect(RowButton.for(item) == nil)
  }

  @Test func theButtonRunsOnlyWhenItsMenuItemIsEnabled() {
    let item = LibraryApp(name: "GoLand", installed: nil, drive: menuApp("GoLand"), place: .drive)
    let button = RowButton.for(item)
    #expect(button?.isEnabled(in: AppMenu.sections(for: item, isBusy: false, moveBlocker: nil)) == true)
    #expect(button?.isEnabled(in: AppMenu.sections(for: item, isBusy: true, moveBlocker: nil)) == false)
    let open = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: menuApp("GoLand", mounted: true), place: .both)
    #expect(RowButton.for(open)?.isEnabled(in: AppMenu.sections(for: open, isBusy: false, moveBlocker: nil)) == false)
    let mac = LibraryApp(name: "GoLand", installed: installedApp("GoLand"), drive: nil, place: .mac)
    #expect(RowButton.for(mac)?.isEnabled(in: AppMenu.sections(for: mac, isBusy: false, moveBlocker: "Quit it")) == false)
  }
}

@Suite struct DockMenuTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  func make(_ apps: [DriveApp], tasks: [MenuBarTask] = [], unreachable: Bool = false) -> MenuBarMenu {
    MenuBarMenu.make(apps: apps, tasks: tasks, unseenFailure: nil, hasNoDrive: false, isUnreachable: unreachable)
  }

  @Test func theDockMenuListsTheAppsToOpenInTheOrderOfTheMenuBar() {
    let menu = make([menuApp("Blender"), menuApp("GoLand", lastUsed: now), menuApp("League of Legends", mounted: true)])
    #expect(menu.dockItems.map(\.title) == ["GoLand", "Blender"])
    #expect(menu.dockItems.map(\.appName) == ["goland", "blender"])
    #expect(menu.dockItems.allSatisfy { $0.isEnabled && $0.submenu.isEmpty })
  }

  @Test func aBusyAppIsDisabledInTheDockMenuAndSaysItsTask() {
    let task = MenuBarTask(key: "steam", title: "Checking Steam on the drive", subtitle: nil, fraction: nil, secondsLeft: nil)
    let item = make([menuApp("Steam")], tasks: [task]).dockItems.first
    #expect(item?.isEnabled == false)
    #expect(item?.subtitle == "Checking Steam on the drive")
  }

  @Test func whenTheDriveDoesNotAnswerTheDockOffersOnlyAppsKeptWhole() {
    let items = make([menuApp("Final Cut Pro", keepsWhole: true), menuApp("GoLand")], unreachable: true).dockItems
    #expect(items.map(\.title) == ["Final Cut Pro"])
    #expect(items.first?.subtitle == "Kept on this Mac")
  }

  @Test func moreThanEightAppsEndWithAllAppsAsASubmenu() {
    let items = make((1...10).map { menuApp("App \($0)") }).dockItems
    #expect(items.count == 9)
    #expect(items.last?.title == "All Apps")
    #expect(items.last?.appName == nil)
    #expect(items.last?.submenu.count == 10)
  }

  @Test func withNothingToOpenTheDockMenuIsEmpty() {
    #expect(make([]).dockItems.isEmpty)
    #expect(make([menuApp("League of Legends", mounted: true)]).dockItems.isEmpty)
  }
}
