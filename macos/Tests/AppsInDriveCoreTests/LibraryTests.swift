import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct LibraryTests {
  func installed(_ name: String, id: String) -> InstalledApp {
    InstalledApp(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: id, version: "1.0")
  }

  func onDrive(
    _ name: String, id: String, kb: Int64 = 4_000_000, localKB: Int64 = 1_000, shadowKB: Int64 = 0,
    failedCheck: String? = nil, lock: WriteLock? = nil
  ) -> DriveApp {
    DriveApp(
      name: name.lowercased(), appFile: "\(name).app", version: "1.0", driveKB: kb, localKB: localKB, shadowKB: shadowKB,
      isMounted: false, link: nil, launcher: nil, bundleID: id, writeLock: lock, failedCheck: failedCheck)
  }

  @Test func listsEachAppOnceWhereverItIs() {
    let items = Library.items(
      installed: [installed("Steam", id: "steam"), installed("Blender", id: "blender")],
      driveApps: [onDrive("Blender", id: "blender"), onDrive("GoLand", id: "goland")], moving: [])
    #expect(items.map(\.name) == ["Blender", "GoLand", "Steam"])
    #expect(items.map(\.place) == [.both, .drive, .mac])
  }

  @Test func findsTheRowOfAnAppMovedToTheDrive() {
    let xcode = installed("Xcode", id: "xcode")
    let items = Library.items(installed: [xcode], driveApps: [onDrive("Xcode", id: "xcode")], moving: [])
    #expect(Library.rowID(of: .installed(xcode.url), in: items) == "drive:xcode")
  }

  @Test func findsTheDriveRowOnceTheOriginalIsGone() {
    let items = Library.items(installed: [], driveApps: [onDrive("Xcode", id: "xcode")], moving: [])
    #expect(Library.rowID(of: .drive("xcode"), in: items) == "drive:xcode")
  }

  @Test func findsNoRowForAnAppNoLongerListed() {
    let items = Library.items(installed: [installed("Steam", id: "steam")], driveApps: [], moving: [])
    #expect(Library.rowID(of: .drive("xcode"), in: items) == nil)
    #expect(Library.rowID(of: .installed(URL(fileURLWithPath: "/Applications/Xcode.app")), in: items) == nil)
  }

  @Test func aMovingAppIsMovingNotOnThisMacOnly() {
    let items = Library.items(installed: [installed("Xcode", id: "xcode")], driveApps: [], moving: ["Xcode"])
    #expect(items.first?.place == .moving)
  }

  @Test func filtersCountAnAppOnBothUnderBoth() {
    let items = Library.items(
      installed: [installed("Steam", id: "steam"), installed("Blender", id: "blender")],
      driveApps: [onDrive("Blender", id: "blender"), onDrive("GoLand", id: "goland")], moving: [])
    let counts = Library.counts(items, busy: [])
    #expect(counts[.all] == 3)
    #expect(counts[.drive] == 2)
    #expect(counts[.mac] == 2)
    #expect(counts[.progress] == 0)
    #expect(counts[.attention] == 0)
  }

  @Test func needsAttentionForAFailedCheckChangesMadeHereOrAnAbandonedLock() {
    let items = Library.items(
      installed: [],
      driveApps: [
        onDrive("Final Cut Pro", id: "fcp", failedCheck: "2026-12-04T09:12:00"),
        onDrive("Resolve", id: "resolve", shadowKB: 1_400_000),
        onDrive("Steam", id: "steam", lock: WriteLock(holder: "Mac mini", since: "21:40", state: .abandoned)),
        onDrive("GoLand", id: "goland", lock: WriteLock(holder: "Mac mini", since: "21:40", state: .otherMac)),
      ], moving: [])
    #expect(items.filter(\.needsAttention).map(\.name) == ["Final Cut Pro", "Resolve", "Steam"])
  }

  @Test func inProgressHoldsMovesAndAppsWithATask() {
    let items = Library.items(
      installed: [installed("Xcode", id: "xcode")], driveApps: [onDrive("GoLand", id: "goland")], moving: ["Xcode"])
    #expect(Library.visible(items, filter: .progress, query: "", sort: .name, busy: ["goland"]).map(\.name) == ["GoLand", "Xcode"])
    #expect(Library.visible(items, filter: .progress, query: "", sort: .name, busy: []).map(\.name) == ["Xcode"])
  }

  @Test func searchesByNameInsideTheFilter() {
    let items = Library.items(
      installed: [installed("Steam", id: "steam")], driveApps: [onDrive("GoLand", id: "goland")], moving: [])
    #expect(Library.visible(items, filter: .all, query: "go", sort: .name, busy: []).map(\.name) == ["GoLand"])
    #expect(Library.visible(items, filter: .mac, query: "go", sort: .name, busy: []).isEmpty)
    #expect(Library.visible(items, filter: .all, query: "  STE ", sort: .name, busy: []).map(\.name) == ["Steam"])
  }

  @Test func sortsBySizeOnThisMac() {
    let items = Library.items(
      installed: [installed("Steam", id: "steam")],
      driveApps: [onDrive("GoLand", id: "goland", localKB: 4_000_000), onDrive("Blender", id: "blender", localKB: 10)],
      moving: [])
    let sizes = [URL(fileURLWithPath: "/Applications/Steam.app"): Int64(700_000_000)]
    let sorted = Library.visible(items, filter: .all, query: "", sort: .sizeHere(sizes), busy: [])
    #expect(sorted.map(\.name) == ["GoLand", "Steam", "Blender"])
  }

  @Test func neverListsAppsInDriveItself() {
    let items = Library.items(
      installed: [installed("Apps in Drive", id: "io.apps-in-drive.app")], driveApps: [], moving: [],
      ownBundleID: "io.apps-in-drive.app")
    #expect(items.isEmpty)
  }
}

@Suite struct ReadingTheDriveTests {
  @Test func saysItReadsTheDriveBeforeTheFirstListEvenWithMacAppsKnown() {
    #expect(LibraryFilter.drive.waitsForTheDrive(hasLoaded: false, total: 33))
    #expect(LibraryFilter.progress.waitsForTheDrive(hasLoaded: false, total: 33))
    #expect(LibraryFilter.attention.waitsForTheDrive(hasLoaded: false, total: 33))
  }

  @Test func theMacFilterNeedsOnlyTheMacApps() {
    #expect(!LibraryFilter.mac.waitsForTheDrive(hasLoaded: false, total: 33))
    #expect(!LibraryFilter.all.waitsForTheDrive(hasLoaded: false, total: 33))
    #expect(LibraryFilter.all.waitsForTheDrive(hasLoaded: false, total: 0))
  }

  @Test func onceTheDriveIsReadAnEmptyListIsReallyEmpty() {
    #expect(!LibraryFilter.drive.waitsForTheDrive(hasLoaded: true, total: 0))
  }
}

@Suite struct DriveColumnTests {
  @Test func readsTheDriveUntilTheFirstListEnds() {
    #expect(DriveColumn.state(hasNoDrive: false, hasLoaded: false, listLoaded: false) == .reading)
  }

  @Test func showsNoSizeWhenTheListFailed() {
    #expect(DriveColumn.state(hasNoDrive: false, hasLoaded: true, listLoaded: false) == .unknown)
  }

  @Test func showsTheSizeOnceTheListIsKnownOrThereIsNoDrive() {
    #expect(DriveColumn.state(hasNoDrive: false, hasLoaded: true, listLoaded: true) == .known)
    #expect(DriveColumn.state(hasNoDrive: true, hasLoaded: false, listLoaded: false) == .known)
  }
}

@Suite struct ChipCountTests {
  @Test func chipsThatDependOnTheDriveShowNoCountWhileItIsReadOrUnread() {
    for column in [DriveColumn.reading, .unknown] {
      for filter in [LibraryFilter.all, .drive, .progress, .attention] {
        #expect(!filter.showsCount(column), "\(filter) \(column)")
      }
    }
  }

  @Test func theMacChipAlwaysCounts() {
    #expect(LibraryFilter.mac.showsCount(.reading))
    #expect(LibraryFilter.mac.showsCount(.unknown))
  }

  @Test func everyChipCountsOnceTheDriveIsKnown() {
    for filter in LibraryFilter.allCases { #expect(filter.showsCount(.known)) }
  }
}
