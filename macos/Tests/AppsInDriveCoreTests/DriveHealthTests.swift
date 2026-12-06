import Foundation
import Testing

@testable import AppsInDriveCore

private let usd = Locale(identifier: "en_US")

private func healthDrive(_ id: String, provider: String = "rclone", storage: String? = nil, name: String? = nil)
  -> DriveInfo
{
  DriveInfo(
    id: id, provider: provider, location: "\(id):apps", cacheMax: "20G", isMounted: false, name: name, storage: storage)
}

private func app(_ name: String, on drive: String, driveKB: Int64, localKB: Int64 = 0, previousKB: Int64? = nil) -> DriveApp
{
  DriveApp(
    name: name, appFile: "\(name).app", version: "1.0", driveKB: driveKB, localKB: localKB, shadowKB: 0,
    isMounted: false, link: nil, launcher: nil, bundleID: nil, hasFingerprint: true, keepsWholeApp: false,
    writeLock: nil, previousVersionKB: previousKB
  ).on(drive)
}

@Suite struct DriveStorageColumnTests {
  @Test func readsTheStorageServiceOfEachDrive() {
    let drives = Porcelain.drives("main\tr2\tr2:apps\t20G\t1\t\tcloudflare\nnas\trclone\tnas:apps\t5G\t0\tWork NAS\t\n")
    #expect(drives.map(\.storage) == ["cloudflare", nil])
  }

  @Test func anOlderEngineWithoutTheColumnGivesNoStorage() {
    #expect(Porcelain.drives("main\tr2\tr2:apps\t20G\t1\n").first?.storage == nil)
  }
}

@Suite struct LeftoverFoldersTests {
  @Test func readsTheFoldersWithNoAppInThem() {
    #expect(CheckReport.parse("ok\t120\t2\t\told-copy,stray\t\t\n")?.leftovers == ["old-copy", "stray"])
    #expect(CheckReport.parse("ok\t120\t2\t\t\t\t\n")?.leftovers == [])
  }
}

@Suite struct DriveCostTests {
  private let gb: Int64 = 1_000_000_000 / 1024

  @Test func r2CountsTheFreeTenGigabytes() {
    let cost = DriveHealth.cost(of: healthDrive("main", provider: "r2", storage: "cloudflare"), kb: 14 * gb, locale: usd)
    #expect(cost.text == "about $0.06 per month")
    #expect(cost.formula == "(14 GB − 10 GB free) × $0.015 per GB")
  }

  @Test func underTheFreeTierIsFree() {
    let cost = DriveHealth.cost(of: healthDrive("main", provider: "r2", storage: "cloudflare"), kb: 3 * gb, locale: usd)
    #expect(cost.text == "free, under the first 10 GB")
  }

  @Test func otherKnownServicesUseTheirListPrice() {
    let cost = DriveHealth.cost(of: healthDrive("b2", provider: "s3", storage: "backblaze"), kb: 20 * gb, locale: usd)
    #expect(cost.text == "about $0.14 per month")
    #expect(cost.formula == "20 GB × $0.00695 per GB")
  }

  @Test func wasabiBillsATerabyteAtLeast() {
    let cost = DriveHealth.cost(of: healthDrive("w", provider: "s3", storage: "wasabi"), kb: 20 * gb, locale: usd)
    #expect(cost.text == "about $7.99 per month")
    #expect(cost.formula == "1,000 GB billed at least × $0.00799 per GB")
  }

  @Test func theFormulaWritesNumbersAndPricesTheWayTheLanguageDoes() {
    let fr = Locale(identifier: "fr_FR")
    let cost = DriveHealth.cost(of: healthDrive("main", provider: "r2", storage: "cloudflare"), kb: 68_600 * gb / 1000, locale: fr)
    let price = 0.015.formatted(.currency(code: "USD").locale(fr).precision(.fractionLength(2...5)))
    #expect(cost.formula == "(68,6 GB − 10 GB free) × \(price) per GB")
    #expect(price.hasPrefix("0,015"))
  }

  @Test func iCloudIsPartOfThePlan() {
    #expect(DriveHealth.cost(of: healthDrive("main", provider: "icloud"), kb: 20 * gb).text == "Part of your iCloud+ plan")
  }

  @Test func saysWhatTheEstimateCovers() {
    #expect(
      DriveHealth.costNote(of: healthDrive("main", provider: "r2"))
        == "Storage only. R2 does not bill downloads; requests are not counted.")
    #expect(
      DriveHealth.costNote(of: healthDrive("b2", provider: "s3", storage: "backblaze"))
        == "Storage only, at the service's list price. Downloads and requests may be billed too, and are not counted.")
    #expect(DriveHealth.costNote(of: healthDrive("main", provider: "icloud")) == "iCloud Drive is not billed per app.")
    #expect(
      DriveHealth.costNote(of: healthDrive("nas", storage: "other"))
        == "Apps in Drive knows the prices of R2, B2, Wasabi and Amazon S3 only.")
  }

  @Test func anUnknownServiceHasNoEstimate() {
    let cost = DriveHealth.cost(of: healthDrive("nas", storage: "other"), kb: 20 * gb)
    #expect(cost.text == "No price known for this service")
    #expect(cost.formula == nil)
  }
}

@Suite struct DriveHealthRowTests {
  private let drives = [
    healthDrive("main", provider: "r2", storage: "cloudflare"), healthDrive("nas", name: "Work NAS"),
    healthDrive("old", name: "Old NAS"),
  ]
  private let apps = [
    app("goland", on: "main", driveKB: 4_000, localKB: 1_000, previousKB: 500),
    app("steam", on: "nas", driveKB: 2_000, localKB: 2_000), app("xcode", on: "main", driveKB: 6_000),
  ]

  @Test func sumsTheImagesAndWhatIsOnThisMacPerDrive() {
    let rows = DriveHealth.rows(drives: drives, apps: apps, reports: [:], unreachable: [:])
    #expect(rows.map(\.usedKB) == [10_500, 2_000, 0])
    #expect(rows.map(\.localKB) == [1_000, 2_000, 0])
    #expect(rows.map(\.name) == ["Cloudflare R2", "Work NAS", "Old NAS"])
  }

  @Test func saysWhatTheLastCheckFound() {
    let reports = [
      "main": CheckReport(kind: "ok", milliseconds: 180, appCount: 2),
      "nas": CheckReport(kind: "readonly", milliseconds: 40, appCount: 1),
    ]
    let rows = DriveHealth.rows(drives: drives, apps: apps, reports: reports, unreachable: ["old": "timeout"])
    #expect(rows.map(\.reachable) == ["Answered in 180 ms", "Answered in 40 ms", "Does not answer"])
    #expect(rows.map(\.readWrite) == ["Read and write", "Read only", "—"])
    #expect(rows.map(\.tone) == [.ok, .warning, .error])
  }

  @Test func aDriveNotCheckedYetSaysSo() {
    let row = DriveHealth.rows(drives: drives, apps: apps, reports: [:], unreachable: [:])[0]
    #expect(row.reachable == "Not checked yet")
    #expect(row.readWrite == "—")
    #expect(row.tone == .unknown)
  }

  @Test func aFailedCheckGivesItsReason() {
    let row = DriveHealth.rows(
      drives: drives, apps: apps, reports: ["main": CheckReport(kind: "keys")], unreachable: [:])[0]
    #expect(row.reachable == "Keys refused")
    #expect(row.tone == .error)
  }

  @Test func leftoversAreCountedAfterACheck() {
    #expect(DriveHealth.leftoversText(nil) == "Not checked yet")
    #expect(DriveHealth.leftoversText(CheckReport(kind: "ok")) == "None found")
    #expect(
      DriveHealth.leftoversText(CheckReport(kind: "ok", leftovers: ["old-copy"]))
        == "1 folder with no app in it: old-copy")
    #expect(
      DriveHealth.leftoversText(CheckReport(kind: "ok", leftovers: ["a", "b"])) == "2 folders with no app in them: a, b")
  }
}
