import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct StorageTests {
  let now = Date(timeIntervalSince1970: 1_796_403_720)
  let gb: Int64 = 1_048_576

  func app(
    _ name: String, localKB: Int64, daysAgo: Int?, mounted: Bool = false, whole: Bool = false, limitKB: Int64? = nil
  ) -> DriveApp {
    DriveApp(
      name: name.lowercased(), appFile: "\(name).app", version: "1", driveKB: 10 * gb, localKB: localKB, shadowKB: 0,
      isMounted: mounted, link: nil, launcher: nil, bundleID: nil, keepsWholeApp: whole, cacheLimitKB: limitKB,
      lastUsed: daysAgo.map { now.addingTimeInterval(-Double($0) * 86_400) })
  }

  @Test func sortsBySizeOnThisMacLargestFirst() {
    let apps = [app("Blender", localKB: gb, daysAgo: 61), app("League", localKB: 6 * gb, daysAgo: 0), app("GoLand", localKB: 4 * gb, daysAgo: 0)]
    #expect(Storage.sorted(apps, by: .sizeHere).map(\.appFile) == ["League.app", "GoLand.app", "Blender.app"])
  }

  @Test func sortsByLastUseNewestFirstAndNeverUsedLast() {
    let apps = [app("Blender", localKB: gb, daysAgo: 61), app("Fresh", localKB: 0, daysAgo: nil), app("League", localKB: 6 * gb, daysAgo: 1)]
    #expect(Storage.sorted(apps, by: .lastUsed).map(\.appFile) == ["League.app", "Blender.app", "Fresh.app"])
  }

  @Test func sortsByName() {
    let apps = [app("League", localKB: 0, daysAgo: nil), app("blender", localKB: 0, daysAgo: nil)]
    #expect(Storage.sorted(apps, by: .name).map(\.appFile) == ["blender.app", "League.app"])
  }

  @Test func idleAppsAreUnusedFor30DaysKeepSomethingHereAndAreClosed() {
    let apps = [
      app("Blender", localKB: gb, daysAgo: 61), app("Resolve", localKB: gb / 2, daysAgo: 75),
      app("Final Cut", localKB: gb, daysAgo: 20), app("Freed", localKB: 0, daysAgo: 90),
      app("Open", localKB: gb, daysAgo: 40, mounted: true), app("Never", localKB: gb, daysAgo: nil),
    ]
    #expect(Storage.idle(apps, now: now).map(\.appFile) == ["Blender.app", "Resolve.app"])
  }

  @Test func offersToFreeIdleAppsOnlyFromOneGigabyte() {
    #expect(Storage.worthFreeing([app("Blender", localKB: gb / 2, daysAgo: 61), app("Resolve", localKB: gb / 2, daysAgo: 75)]))
    #expect(!Storage.worthFreeing([app("Blender", localKB: gb / 2, daysAgo: 61)]))
  }

  @Test func theCacheIsNearlyFullFrom90Percent() {
    #expect(Storage.nearlyFull(usedBytes: 18 << 30, limitBytes: 20 << 30))
    #expect(!Storage.nearlyFull(usedBytes: 17 << 30, limitBytes: 20 << 30))
    #expect(!Storage.nearlyFull(usedBytes: 1, limitBytes: 0))
  }

  @Test func saysWhenAnAppWasLastUsed() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let en = Locale(identifier: "en_US")
    #expect(Storage.lastUsedText(now.addingTimeInterval(-3_600), now: now, calendar: calendar, locale: en) == "Today")
    #expect(Storage.lastUsedText(now.addingTimeInterval(-86_400), now: now, calendar: calendar, locale: en) == "Yesterday")
    #expect(Storage.lastUsedText(now.addingTimeInterval(-22 * 86_400), now: now, calendar: calendar, locale: en) == "November 12")
    #expect(Storage.lastUsedText(nil, now: now, calendar: calendar, locale: en) == "Not on this Mac yet")
  }

  @Test func anAppOnThisMacWithNoRecordedSessionIsNotCalledNotOnThisMacYet() {
    #expect(Storage.lastUsedText(of: app("League", localKB: 6 * gb, daysAgo: nil), now: now) == "Unknown")
    #expect(Storage.lastUsedText(of: app("League", localKB: 6 * gb, daysAgo: nil, mounted: true), now: now) == "Now")
    #expect(Storage.lastUsedText(of: app("League", localKB: 6 * gb, daysAgo: 3, mounted: true), now: now) == "Now")
    #expect(Storage.lastUsedText(of: app("Blender", localKB: 0, daysAgo: nil), now: now) == "Not on this Mac yet")
  }

  @Test func appsKeptWholeThatNeedMoreThanTheLimitGetAWindowWarning() {
    #expect(
      Storage.keptDoNotFit(keptBytes: 24 << 30, limitBytes: 20 << 30)
        == "The apps kept whole on this Mac need \(Bytes.text(24 << 30)), more than the \(Bytes.text(20 << 30)) limit, so parts of them will be removed. Raise the limit, or keep fewer apps whole.")
  }

  @Test func appsKeptWholeThatFitTheLimitGetNoWarning() {
    #expect(Storage.keptDoNotFit(keptBytes: 20 << 30, limitBytes: 20 << 30) == nil)
    #expect(Storage.keptDoNotFit(keptBytes: 0, limitBytes: 20 << 30) == nil)
    #expect(Storage.keptDoNotFit(keptBytes: 5 << 30, limitBytes: 0) == nil)
  }

  @Test func theLimitChoiceIsWholeAppALimitOrNone() {
    #expect(StorageLimit(app("A", localKB: 0, daysAgo: nil, whole: true, limitKB: gb)) == .wholeApp)
    #expect(StorageLimit(app("A", localKB: 0, daysAgo: nil, limitKB: 2 * gb)) == .atMost(2 * gb))
    #expect(StorageLimit(app("A", localKB: 0, daysAgo: nil)) == .none)
  }
}

@Suite struct HomeFolderTests {
  let user = URL(fileURLWithPath: "/Users/someone")

  @Test func usesTheFolderTheEngineIsToldToUse() {
    let url = HomeFolder.url(environment: ["APPS_IN_DRIVE_HOME": "/tmp/scratch/home"], userHome: user)
    #expect(url.path == "/tmp/scratch/home")
  }

  @Test func defaultsToApplicationSupport() {
    #expect(HomeFolder.url(environment: [:], userHome: user).path == "/Users/someone/Library/Application Support/apps-in-drive")
    #expect(HomeFolder.url(environment: ["APPS_IN_DRIVE_HOME": ""], userHome: user).path.hasSuffix("Application Support/apps-in-drive"))
  }
}
