import Foundation

public enum Provider: String, CaseIterable, Identifiable, Sendable {
  case r2, s3, rclone, icloud
  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .r2: "Cloudflare R2"
    case .s3: String(localized: "Other S3 storage")
    case .rclone: String(localized: "Existing rclone remote")
    case .icloud: "iCloud Drive"
    }
  }
}

public struct DriveSettings: Equatable, Sendable {
  public var provider: Provider
  public var endpoint: String
  public var region: String
  public var bucket: String
  public var remote: String
  public var cacheMax: String
  public var name: String?

  public init(
    provider: Provider, endpoint: String, region: String, bucket: String, remote: String, cacheMax: String,
    name: String? = nil
  ) {
    self.provider = provider
    self.endpoint = endpoint
    self.region = region
    self.bucket = bucket
    self.remote = remote
    self.cacheMax = cacheMax
    self.name = name
  }

  public static let empty = DriveSettings(provider: .icloud, endpoint: "", region: "", bucket: "", remote: "", cacheMax: "20G")

  public static func parse(_ text: String) -> DriveSettings {
    var values: [String: String] = [:]
    for line in text.split(separator: "\n") {
      guard let eq = line.firstIndex(of: "=") else { continue }
      values[String(line[..<eq])] = String(line[line.index(after: eq)...])
    }
    return DriveSettings(
      provider: values["provider"].flatMap(Provider.init(rawValue:)) ?? .icloud,
      endpoint: values["endpoint"] ?? "",
      region: values["region"] ?? "",
      bucket: values["bucket"] ?? "",
      remote: values["remote"] ?? "",
      cacheMax: values["cache_max"] ?? "20G",
      name: values["name"].flatMap { $0.isEmpty ? nil : $0 })
  }

  public var serialized: String {
    [
      "provider=\(provider.rawValue)", "endpoint=\(endpoint)", "region=\(region)",
      "bucket=\(bucket)", "remote=\(remote)", "cache_max=\(cacheMax)",
    ].joined(separator: "\n") + "\n" + (cleanName.map { "name=\($0)\n" } ?? "")
  }

  private var cleanName: String? {
    guard let name else { return nil }
    let clean = name.components(separatedBy: .controlCharacters).joined(separator: " ")
      .trimmingCharacters(in: .whitespaces)
    return clean.isEmpty ? nil : clean
  }

  public var engineRemote: String? {
    switch provider {
    case .r2: "r2:\(bucket)"
    case .s3: "s3:\(bucket)"
    case .rclone: remote
    case .icloud: nil
    }
  }

  public var needsKeys: Bool { provider == .r2 || provider == .s3 }
}

public enum R2Address {
  public static var notRecognized: String {
    String(
      localized:
        "This is not an R2 address. Paste the S3 API address from the bucket settings in Cloudflare (it ends in r2.cloudflarestorage.com), or your Account ID."
    )
  }

  public static func parse(_ input: String) -> (endpoint: String, bucket: String?)? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.range(of: #"^[0-9a-f]{32}$"#, options: .regularExpression) != nil {
      return ("https://\(text).r2.cloudflarestorage.com", nil)
    }
    guard let url = URL(string: text), url.scheme == "https", let host = url.host,
      host.range(of: #"^[0-9a-f]{32}(\.[a-z]+)?\.r2\.cloudflarestorage\.com$"#, options: .regularExpression) != nil
    else { return nil }
    let bucket = url.path.split(separator: "/").first.map(String.init)
    return ("https://\(host)", bucket)
  }
}

public enum Slug {
  public static func make(_ appFileName: String) -> String {
    var base = appFileName.trimmingCharacters(in: .whitespaces)
    if base.hasSuffix(".app") { base.removeLast(4) }
    var out = ""
    var pendingDash = false
    for scalar in base.lowercased().unicodeScalars {
      if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
        if pendingDash && !out.isEmpty { out.append("-") }
        out.unicodeScalars.append(scalar)
        pendingDash = false
      } else {
        pendingDash = true
      }
    }
    return out
  }
}

public enum RcloneProgress {
  public static func fraction(in line: String) -> Double? {
    guard line.contains("NOTICE:"), let match = line.range(of: #", (\d{1,3})%,"#, options: .regularExpression) else {
      return nil
    }
    let digits = line[match].filter(\.isNumber)
    return Double(digits).map { $0 / 100 }
  }

  public static func bytes(in line: String) -> (done: Int64, total: Int64)? {
    let size = #"([0-9.]+) (B|KiB|MiB|GiB|TiB)"#
    guard line.contains("NOTICE:"),
      let regex = try? NSRegularExpression(pattern: size + " / " + size + ","),
      let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
    else { return nil }
    func value(_ number: Int, _ unit: Int) -> Int64? {
      guard let n = Range(match.range(at: number), in: line).flatMap({ Double(line[$0]) }),
        let u = Range(match.range(at: unit), in: line).map({ String(line[$0]) }),
        let power = ["B", "KiB", "MiB", "GiB", "TiB"].firstIndex(of: u)
      else { return nil }
      return Int64((n * pow(1024, Double(power))).rounded())
    }
    guard let done = value(1, 2), let total = value(3, 4) else { return nil }
    return (done, total)
  }
}

public struct ImportedS3Remote: Equatable, Sendable {
  public let endpoint: String
  public let region: String
  public let accessKeyID: String
  public let secretAccessKey: String
  public let isCloudflare: Bool
}

public enum RcloneImport {
  public static func s3Remote(named name: String, inDump data: Data) -> ImportedS3Remote? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]],
      let remote = root[name], remote["type"] == "s3",
      let key = remote["access_key_id"], let secret = remote["secret_access_key"]
    else { return nil }
    return ImportedS3Remote(
      endpoint: remote["endpoint"] ?? "", region: remote["region"] ?? "",
      accessKeyID: key, secretAccessKey: secret, isCloudflare: remote["provider"] == "Cloudflare")
  }
}

public enum RcloneImportOutcome: Equatable, Sendable {
  case found(ImportedS3Remote)
  case missing, notS3, noKeys, noRclone, unreadable

  public var isNote: Bool { self == .missing || self == .notS3 }

  public func text(remote: String) -> String {
    switch self {
    case .found: String(localized: "Settings imported, click \"Save and test\"")
    case .missing: String(localized: "rclone has no remote called “\(remote)”. Enter the address and the keys here instead.")
    case .notS3:
      String(localized: "“\(remote)” is not an S3 remote, so its keys cannot move to the keychain: its settings stay in rclone.")
    case .noKeys: String(localized: "“\(remote)” has no keys saved in rclone. Enter them here instead.")
    case .noRclone:
      String(localized: "rclone is not on this Mac, so there is nothing to import. Enter the address and the keys here instead.")
    case .unreadable:
      String(localized: "rclone could not read its settings (they may be encrypted). Enter the address and the keys here instead.")
    }
  }
}

extension RcloneImport {
  public static func lookup(named name: String, inDump data: Data) -> RcloneImportOutcome {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unreadable }
    guard let remote = root[name] as? [String: Any] else { return .missing }
    guard remote["type"] as? String == "s3" else { return .notS3 }
    guard let key = remote["access_key_id"] as? String, let secret = remote["secret_access_key"] as? String,
      !key.isEmpty, !secret.isEmpty
    else { return .noKeys }
    return .found(
      ImportedS3Remote(
        endpoint: remote["endpoint"] as? String ?? "", region: remote["region"] as? String ?? "",
        accessKeyID: key, secretAccessKey: secret, isCloudflare: remote["provider"] as? String == "Cloudflare"))
  }

  public static func folderNote(remote: String) -> String {
    String(
      localized:
        "“\(remote)” is a folder inside a bucket. Only a whole bucket can keep its keys in the keychain, so this drive stays set up through rclone.")
  }

  public static func remoteName(of remote: String) -> String? {
    guard !remote.hasPrefix("/"), let colon = remote.firstIndex(of: ":"), colon != remote.startIndex else { return nil }
    return String(remote[..<colon])
  }

  public static func driveSettings(remote: String, imported: ImportedS3Remote, cacheMax: String) -> DriveSettings? {
    guard let colon = remote.firstIndex(of: ":") else { return nil }
    var path = String(remote[remote.index(after: colon)...])
    while path.hasSuffix("/") { path.removeLast() }
    guard !path.isEmpty, !path.contains("/") else { return nil }
    return DriveSettings(
      provider: imported.isCloudflare ? .r2 : .s3, endpoint: imported.endpoint,
      region: imported.isCloudflare ? "auto" : imported.region, bucket: path, remote: "", cacheMax: cacheMax)
  }
}
