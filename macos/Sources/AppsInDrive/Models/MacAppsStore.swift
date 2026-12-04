import AppsInDriveCore
import Foundation
import Observation

@MainActor @Observable
final class MacAppsStore {
  private(set) var apps: [InstalledApp] = []
  private(set) var sizes: [URL: Int64] = [:]
  private(set) var isScanning = false

  func reload() async {
    isScanning = true
    let found = await Task.detached { InstalledApps.scan(InstalledApps.defaultFolders) }.value
    apps = found
    isScanning = false
    for app in found where sizes[app.url] == nil {
      let url = app.url
      sizes[url] = await Task.detached(priority: .utility) { InstalledApps.allocatedSize(of: url) }.value
    }
  }

  var sortedApps: [InstalledApp] {
    apps
      .filter { $0.bundleID != Bundle.main.bundleIdentifier }
      .sorted { (sizes[$0.url] ?? -1) > (sizes[$1.url] ?? -1) }
  }

  func add(_ app: InstalledApp) async {
    if !apps.contains(where: { $0.url == app.url }) { apps.append(app) }
    guard sizes[app.url] == nil else { return }
    let url = app.url
    sizes[url] = await Task.detached(priority: .utility) { InstalledApps.allocatedSize(of: url) }.value
  }

  func forget(_ app: InstalledApp) {
    apps.removeAll { $0.url == app.url }
  }
}
