import Foundation

public enum SetupPlace: String, CaseIterable, Identifiable, Sendable {
  case r2, icloud, b2, wasabi, aws, other
  public var id: String { rawValue }

  public var name: String {
    switch self {
    case .r2: "Cloudflare R2"
    case .icloud: "iCloud Drive"
    case .b2: "Backblaze B2"
    case .wasabi: "Wasabi"
    case .aws: "Amazon S3"
    case .other: String(localized: "Something else")
    }
  }

  public var company: String {
    switch self {
    case .r2: "Cloudflare"
    case .b2: "Backblaze"
    case .aws: "AWS"
    default: name
    }
  }

  public var note: String {
    switch self {
    case .r2: String(localized: "Downloads are free. Needs a Cloudflare account and a payment method.")
    case .icloud: String(localized: "No keys, nothing to install. Its speed varies a lot during a day.")
    case .b2: String(localized: "The lowest price per GB here. Uses an application key limited to the bucket.")
    case .wasabi: String(localized: "Billed for at least 1 TB, and each file for at least 90 days.")
    case .aws: String(localized: "Downloads are billed too, at every first launch on a Mac.")
    case .other: String(localized: "Another S3 storage (Scaleway, MinIO…) or a remote set up with rclone config: a NAS, Google Drive…")
    }
  }

  public var symbol: String {
    switch self {
    case .icloud: "icloud"
    case .other: "server.rack"
    default: "cloud"
    }
  }

  public var isRecommended: Bool { self == .r2 }

  public var regions: [String] {
    switch self {
    case .b2: ["eu-central-003", "us-west-004", "us-east-005"]
    case .wasabi: ["eu-central-2", "us-east-1", "ap-northeast-1"]
    case .aws: ["eu-west-3", "us-east-1", "eu-central-1"]
    default: []
    }
  }

  public func endpoint(region: String) -> String? {
    switch self {
    case .b2: "https://s3.\(region).backblazeb2.com"
    case .wasabi: "https://s3.\(region).wasabisys.com"
    case .aws: "https://s3.\(region).amazonaws.com"
    default: nil
    }
  }

  var costKey: String? {
    switch self {
    case .r2: "cloudflare"
    case .b2: "backblaze"
    case .wasabi: "wasabi"
    case .aws: "aws"
    default: nil
    }
  }

  public func costText(libraryGB: Int, locale: Locale = .current) -> String {
    switch self {
    case .icloud: return String(localized: "In your iCloud+ plan")
    case .other: return String(localized: "Depends on the service")
    default: break
    }
    let kb = Int64(libraryGB) * 1_000_000_000 / 1024
    guard let usd = StorageCost.monthlyUSD(storage: costKey, kb: kb) else {
      return String(localized: "Depends on the service")
    }
    if usd == 0 { return String(localized: "Free (first 10 GB)") }
    let format = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale).precision(.fractionLength(2))
    let price = (usd < 0.01 ? 0.01 : usd).formatted(format)
    return switch (usd < 0.01, self == .aws) {
    case (true, true): String(localized: "under \(price)/month plus downloads")
    case (true, false): String(localized: "under \(price)/month")
    case (false, true): String(localized: "≈ \(price)/month plus downloads")
    case (false, false): String(localized: "≈ \(price)/month")
    }
  }
}

public struct SetupDraft: Equatable, Sendable {
  public var place: SetupPlace = .r2
  public var r2Address = ""
  public var bucket = "apps-in-drive"
  public var regions: [SetupPlace: String] = [.b2: "eu-central-003", .wasabi: "eu-central-2", .aws: "eu-west-3"]
  public var usesRcloneRemote = false
  public var endpoint = ""
  public var region = ""
  public var remote = ""
  public var accessKeyID = ""
  public var secretAccessKey = ""
  public var cacheMax = "20G"

  public init() {}

  public var needsKeys: Bool { place != .icloud && !(place == .other && usesRcloneRemote) }

  public var keys: StorageKeys? {
    guard needsKeys else { return nil }
    let key = accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines)
    let secret = secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty, !secret.isEmpty else { return nil }
    return StorageKeys(accessKeyID: key, secretAccessKey: secret)
  }

  public var isComplete: Bool { driveSettings != nil && (!needsKeys || keys != nil) }

  public var driveSettings: DriveSettings? {
    let bucket = bucket.trimmingCharacters(in: .whitespacesAndNewlines)
    func s3(_ provider: Provider, _ endpoint: String, _ region: String) -> DriveSettings? {
      guard !endpoint.isEmpty, !bucket.isEmpty else { return nil }
      return DriveSettings(provider: provider, endpoint: endpoint, region: region, bucket: bucket, remote: "", cacheMax: cacheMax)
    }
    switch place {
    case .icloud:
      return DriveSettings(provider: .icloud, endpoint: "", region: "", bucket: "", remote: "", cacheMax: cacheMax)
    case .r2:
      guard let parsed = R2Address.parse(r2Address) else { return nil }
      guard let pasted = parsed.bucket else { return s3(.r2, parsed.endpoint, "auto") }
      return DriveSettings(
        provider: .r2, endpoint: parsed.endpoint, region: "auto", bucket: pasted, remote: "", cacheMax: cacheMax)
    case .b2, .wasabi, .aws:
      let region = regions[place] ?? place.regions[0]
      return s3(.s3, place.endpoint(region: region) ?? "", region)
    case .other:
      if usesRcloneRemote {
        let remote = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard RcloneImport.remoteName(of: remote) != nil else { return nil }
        return DriveSettings(provider: .rclone, endpoint: "", region: "", bucket: "", remote: remote, cacheMax: cacheMax)
      }
      return s3(
        .s3, endpoint.trimmingCharacters(in: .whitespacesAndNewlines), region.trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }

  public var serviceName: String {
    guard place == .other else { return place.name }
    return usesRcloneRemote ? (RcloneImport.remoteName(of: remote).map { String(localized: "the remote \($0)") } ?? String(localized: "the remote")) : String(localized: "the S3 storage")
  }

  public var company: String { place == .other ? serviceName : place.company }

  public var bucketShown: String {
    if place == .other && usesRcloneRemote { return remote }
    return driveSettings?.bucket ?? bucket
  }
}

public enum SetupStep: Int, CaseIterable, Sendable {
  case welcome, place, keys, test, space, firstApp

  public var number: Int? { self == .welcome ? nil : rawValue }

  public var title: String {
    switch self {
    case .welcome: String(localized: "Welcome")
    case .place: String(localized: "Where apps live")
    case .keys: String(localized: "Keys")
    case .test: String(localized: "Connection test")
    case .space: String(localized: "Space on this Mac")
    case .firstApp: String(localized: "First app")
    }
  }

  public func next(place: SetupPlace) -> SetupStep? {
    guard let next = SetupStep(rawValue: rawValue + 1) else { return nil }
    return next == .space && place == .icloud ? .firstApp : next
  }

  public func previous(place: SetupPlace) -> SetupStep? {
    guard let previous = SetupStep(rawValue: rawValue - 1) else { return nil }
    return previous == .space && place == .icloud ? .test : previous
  }
}

public struct CheckReport: Equatable, Sendable {
  public var kind: String
  public var milliseconds: Int?
  public var appCount: Int?
  public var detail: String
  public var leftovers: [String]
  public var uploadBytesPerSecond: Double?
  public var downloadBytesPerSecond: Double?
  public var takenBy: String?

  public init(
    kind: String, milliseconds: Int? = nil, appCount: Int? = nil, detail: String = "", leftovers: [String] = [],
    uploadBytesPerSecond: Double? = nil, downloadBytesPerSecond: Double? = nil
  ) {
    self.leftovers = leftovers
    self.kind = kind
    self.milliseconds = milliseconds
    self.appCount = appCount
    self.detail = detail
    self.uploadBytesPerSecond = uploadBytesPerSecond
    self.downloadBytesPerSecond = downloadBytesPerSecond
  }

  static let kinds: Set = ["ok", "readonly", "keys", "nokeys", "nobucket", "unreachable", "offline", "error"]

  public static func taken(by drive: String) -> CheckReport {
    var report = CheckReport(kind: "taken", detail: "drives.storage-taken")
    report.takenBy = drive
    return report
  }

  public init(failure error: Error) {
    let engineError = error as? EngineError
    let missing = engineError?.code == "setup.rclone-missing" || engineError?.message.contains("rclone not found") == true
    self.init(kind: missing ? "norclone" : "error", detail: engineError?.details ?? error.localizedDescription)
  }

  public static func parse(_ output: String) -> CheckReport? {
    guard let line = output.split(separator: "\n").first else { return nil }
    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard f.count >= 4, kinds.contains(f[0]) else { return nil }
    func value(_ i: Int) -> String? { i < f.count && !f[i].isEmpty ? f[i] : nil }
    return CheckReport(
      kind: f[0], milliseconds: value(1).flatMap { Int($0) }, appCount: value(2).flatMap { Int($0) },
      detail: f[3].replacing(#/^\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2} [A-Z]+ ?: ?/#, with: ""),
      leftovers: value(4).map { $0.split(separator: ",").map(String.init) } ?? [],
      uploadBytesPerSecond: value(5).flatMap { Double($0) }, downloadBytesPerSecond: value(6).flatMap { Double($0) })
  }
}

public enum SetupCheck: String, Sendable {
  case rclone, online, keys, bucket, write, speed, icloudOn, folder
}

public struct SetupCheckResult: Equatable, Sendable {
  public enum State: Equatable, Sendable { case passed, failed, notRun }
  public let check: SetupCheck
  public let state: State
  public let text: String
}

public enum SetupTest {
  public static let slowBytesPerSecond = 5_000_000.0

  public static func checks(place: SetupPlace, usesRcloneRemote: Bool) -> [SetupCheck] {
    if place == .icloud { return [.icloudOn, .folder] }
    return usesRcloneRemote && place == .other
      ? [.rclone, .online, .bucket, .write, .speed] : [.rclone, .online, .keys, .bucket, .write, .speed]
  }

  public static func title(_ check: SetupCheck, draft: SetupDraft) -> String {
    switch check {
    case .rclone: String(localized: "rclone is ready")
    case .online: String(localized: "This Mac reaches \(draft.serviceName)")
    case .keys: String(localized: "The keys are accepted")
    case .bucket:
      draft.place == .other && draft.usesRcloneRemote
        ? String(localized: "The folder \(draft.bucketShown) exists") : String(localized: "The bucket \(draft.bucketShown) exists")
    case .write: String(localized: "Apps in Drive can write, read back and delete a test file")
    case .speed: String(localized: "Speed from this Mac")
    case .icloudOn: String(localized: "iCloud Drive is on for this Mac")
    case .folder: String(localized: "The apps-in-drive folder is ready")
    }
  }

  public static func failedCheck(kind: String, place: SetupPlace) -> SetupCheck? {
    switch kind {
    case "ok": nil
    case "norclone": .rclone
    case "noicloud": .icloudOn
    case "keys", "nokeys": .keys
    case "nobucket": place == .icloud ? .folder : .bucket
    case "taken": .bucket
    case "readonly": .write
    default: .online
    }
  }

  public static func results(checks: [SetupCheck], report: CheckReport, place: SetupPlace) -> [SetupCheckResult] {
    let failed = failedCheck(kind: report.kind, place: place)
    let failedIndex = failed.flatMap { checks.firstIndex(of: $0) }
    return checks.enumerated().map { index, check in
      if let failedIndex, index > failedIndex { return SetupCheckResult(check: check, state: .notRun, text: String(localized: "Not run")) }
      if index == failedIndex { return SetupCheckResult(check: check, state: .failed, text: "") }
      return SetupCheckResult(check: check, state: .passed, text: passText(check, report: report))
    }
  }

  static func passText(_ check: SetupCheck, report: CheckReport) -> String {
    switch check {
    case .rclone: return String(localized: "Installed")
    case .online:
      return report.milliseconds.map { String(localized: "Answered in \($0) ms") } ?? String(localized: "Answered")
    case .keys: return String(localized: "Accepted. Saved in the keychain once the test passes.")
    case .bucket, .folder:
      let count = report.appCount ?? 0
      return switch count {
      case 0: String(localized: "Empty, ready for a first app")
      case 1: String(localized: "Holds 1 app, moved from another Mac")
      default: String(localized: "Holds \(count) apps, moved from another Mac")
      }
    case .write: return String(localized: "Read and write allowed")
    case .icloudOn: return String(localized: "Signed in, iCloud Drive turned on")
    case .speed:
      guard let up = report.uploadBytesPerSecond, let down = report.downloadBytesPerSecond else {
        return String(localized: "Not measured")
      }
      let download = TransferSpeed.text(bytesPerSecond: down), upload = TransferSpeed.text(bytesPerSecond: up)
      guard min(up, down) < slowBytesPerSecond else { return String(localized: "Download \(download) · upload \(upload)") }
      return String(
        localized: "Download \(download) · upload \(upload). Moving apps and first launches will be slow on this network.")
    }
  }

  public static func failureText(_ check: SetupCheck, report: CheckReport, draft: SetupDraft) -> String {
    guard check == .bucket, report.kind == "taken", let drive = report.takenBy else {
      return failureText(check, kind: report.kind, draft: draft)
    }
    return draft.place == .other && draft.usesRcloneRemote
      ? String(localized: "The folder \(draft.bucketShown) is already the drive \(drive). Choose another folder, or keep using \(drive).")
      : String(localized: "The bucket \(draft.bucketShown) is already the drive \(drive). Choose another bucket, or keep using \(drive).")
  }

  public static func failureText(_ check: SetupCheck, kind: String, draft: SetupDraft) -> String {
    let service = draft.serviceName
    let sentenceStart = service.prefix(1).uppercased() + service.dropFirst()
    switch check {
    case .rclone:
      return String(localized: "rclone is not on this Mac. Apps in Drive uses it to reach \(service).")
    case .online:
      if kind == "offline" {
        return String(localized: "This Mac is not connected to the internet, so \(service) could not be reached. Connect to a network, then test again.")
      }
      if kind == "unreachable" {
        return String(localized: "\(sentenceStart) does not answer. The address may have a typo, or the network blocks it.")
      }
      if draft.place == .other && draft.usesRcloneRemote {
        return String(localized: "\(sentenceStart) could not be reached. Check that it exists in rclone config and that its server answers, then test again.")
      }
      return String(localized: "\(sentenceStart) could not be reached. Check the address, the bucket and the keys, then test again.")
    case .keys:
      if kind == "nokeys" { return String(localized: "No keys were given. Enter the Access Key ID and the Secret Access Key.") }
      return String(localized: "\(draft.company) refused the Access Key ID. It may have a typo, or the token was deleted. Copy both keys again from the page where the token was made, or make a new token.")
    case .bucket:
      if draft.place == .other && draft.usesRcloneRemote {
        return String(localized: "There is no folder \(draft.bucketShown). Create it on the remote, or correct the path.")
      }
      return String(localized: "There is no bucket named \(draft.bucketShown) in this \(draft.company) account. Create it, or correct the name.")
    case .write:
      return String(localized: "The key can read the bucket but not write to it. Moving apps and saving updates need writing. Make a token with the Object Read & Write permission and enter its keys.")
    case .icloudOn:
      return String(localized: "iCloud Drive is off on this Mac. Turn it on in System Settings, then your name, then iCloud.")
    case .folder:
      return String(localized: "The apps-in-drive folder could not be made in iCloud Drive.")
    case .speed:
      return ""
    }
  }
}

public enum SetupSpace {
  public static let choicesGB = [10, 20, 50, 100]
  public static let keepFreeGB = 20

  public static func isAllowed(_ gb: Int, freeGB: Int) -> Bool { gb <= freeGB - keepFreeGB }

  public static func recommendedGB(freeGB: Int) -> Int {
    let wanted = freeGB > 250 ? 50 : 20
    return choicesGB.filter { $0 <= wanted && isAllowed($0, freeGB: freeGB) }.last ?? choicesGB[0]
  }

  public static func text(_ gb: Int) -> String {
    switch gb {
    case 10: String(localized: "Enough for the startup parts of one large game. Other apps download more at each launch.")
    case 20: String(localized: "League of Legends reads about 6 GB at each launch. 20 GB keeps that, and the startup parts of two or three more apps.")
    case 50: String(localized: "For several games, or to keep one large game whole for playing offline.")
    default: String(localized: "Keeps most of a 60 GB library on this Mac.")
    }
  }
}

public struct AppCompatibility: Equatable, Sendable {
  public enum Level: Equatable, Sendable { case works, partly, untested }
  public let level: Level
  public let note: String
  public let opensWithRiotClient: Bool
}

public struct AppSuggestion: Identifiable, Equatable, Sendable {
  public var id: URL { app.url }
  public let app: InstalledApp
  public let bytes: Int64
  public let compatibility: AppCompatibility
}

public enum FirstApp {
  public static let minimumBytes: Int64 = 1_000_000_000
  public static let riotClientBundleID = "com.riotgames.RiotGames.RiotClient"

  public static func suggestions(_ apps: [InstalledApp], sizes: [URL: Int64]) -> [AppSuggestion] {
    apps.compactMap { app in
      guard let bytes = sizes[app.url], bytes >= minimumBytes else { return nil }
      return AppSuggestion(app: app, bytes: bytes, compatibility: compatibility(of: app))
    }
    .sorted { $0.bytes > $1.bytes }
  }

  public static func hiddenCount(_ apps: [InstalledApp], sizes: [URL: Int64]) -> Int {
    apps.filter { (sizes[$0.url] ?? 0) < minimumBytes }.count
  }

  public static func preselected(_ suggestions: [AppSuggestion]) -> AppSuggestion? {
    suggestions.first { $0.compatibility.level == .works } ?? suggestions.first
  }

  public static func compatibility(of app: InstalledApp) -> AppCompatibility {
    switch (app.bundleID, app.name) {
    case ("com.riotgames.leagueoflegends", _), (_, "League of Legends"):
      AppCompatibility(
        level: .works, note: String(localized: "Tested on Cloudflare R2: works. Opens through the Riot Client."), opensWithRiotClient: true)
    case (_, "Teamfight Tactics"):
      AppCompatibility(
        level: .partly,
        note: String(localized: "Moved to a drive in testing, not launched from it yet. Same setup as League of Legends."),
        opensWithRiotClient: true)
    case ("com.jetbrains.goland", _):
      AppCompatibility(
        level: .works,
        note: String(localized: "Tested on R2 and iCloud Drive: works. First launch on a Mac about 5 min, then about 25 s."),
        opensWithRiotClient: false)
    default:
      AppCompatibility(level: .untested, note: String(localized: "Not tested yet."), opensWithRiotClient: false)
    }
  }

  public static func uploadText(bytes: Int64, bytesPerSecond: Double?, locale: Locale = .current) -> String? {
    guard let bytesPerSecond, bytesPerSecond > 0 else { return nil }
    return TimeLeft.span(seconds: Int((Double(bytes) / bytesPerSecond).rounded()), locale: locale)
  }
}
