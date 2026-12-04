import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct LibraryView: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  let onMove: (InstalledApp) -> Void
  let onRemoveOriginal: (InstalledApp, DriveApp) -> Void
  let onOpenSettings: () -> Void
  @AppStorage("libraryFilter") private var filter: LibraryFilter = .all
  @AppStorage("librarySortBySize") private var sortBySize = false
  @State private var query = ""
  @State private var detail: String?
  @State private var returnTo: String?

  private var moving: [String: (MoveProgress, String?)] {
    var found: [String: (MoveProgress, String?)] = [:]
    for case .moving(let progress, let appName, let detail) in drive.activities.values { found[appName] = (progress, detail) }
    return found
  }

  private var busy: Set<String> { Set(drive.activities.keys.filter { !$0.hasPrefix("move:") }) }

  private var items: [LibraryApp] {
    Library.items(
      installed: macApps.apps, driveApps: drive.apps, moving: Set(moving.keys), ownBundleID: Bundle.main.bundleIdentifier)
  }

  var body: some View {
    if let name = detail {
      AppDetailView(
        drive: drive, name: name, original: items.first { $0.drive?.name == name }?.installed,
        onBack: {
          returnTo = "drive:\(name)"
          detail = nil
        },
        onRemoveOriginal: onRemoveOriginal)
    } else {
      library
    }
  }

  @ViewBuilder private var library: some View {
    let items = items
    let counts = Library.counts(items, busy: busy)
    let shown = Library.visible(
      items, filter: filter, query: query, sort: sortBySize ? .sizeHere(macApps.sizes) : .name, busy: busy)
    VStack(spacing: 0) {
      chips(counts)
      Divider()
      ScrollViewReader { proxy in
        List(shown) { item in row(item) }
          .overlay { emptyState(shown.isEmpty, total: items.count) }
          .onAppear {
            guard let id = returnTo else { return }
            returnTo = nil
            proxy.scrollTo(id, anchor: .center)
          }
      }
    }
    .navigationTitle("Library")
    .searchable(text: $query, placement: .toolbar, prompt: "Search apps")
    .toolbar {
      Picker("Sort by", selection: $sortBySize) {
        Text("Name").tag(false)
        Text("Size on this Mac").tag(true)
      }
      .pickerStyle(.menu)
      .fixedSize()
      Button {
        Task {
          async let driveRead: Void = drive.refresh()
          async let macScan: Void = macApps.reload()
          _ = await (driveRead, macScan)
        }
      } label: {
        Label("Refresh", systemImage: "arrow.clockwise")
      }
    }
  }

  private func chips(_ counts: [LibraryFilter: Int]) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: Spacing.s) {
        ForEach(LibraryFilter.allCases, id: \.self) { chip($0, count: counts[$0] ?? 0) }
      }
      .padding(.horizontal, Spacing.xl)
      .padding(.vertical, Spacing.s)
    }
  }

  @ViewBuilder private func chip(_ value: LibraryFilter, count: Int) -> some View {
    let label = HStack(spacing: Spacing.xs) {
      Text(value.title)
      Text("\(count)").monospacedDigit()
        .foregroundStyle(value == .attention && count > 0 && filter != value ? Palette.warning : Palette.inkMuted)
        .fontWeight(value == .attention && count > 0 ? .semibold : .regular)
    }
    if filter == value {
      Button { filter = value } label: { label }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .accessibilityAddTraits(.isSelected)
    } else {
      Button { filter = value } label: { label }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
  }

  @ViewBuilder private func row(_ item: LibraryApp) -> some View {
    if let (progress, detail) = moving[item.name], item.place == .moving {
      HStack(alignment: .top, spacing: Spacing.m) {
        AppIcon(image: item.installed.map { NSWorkspace.shared.icon(forFile: $0.url.path) })
        StepProgress(StepProgressModel(progress: progress, appName: item.name), detail: detail)
      }
      .padding(.vertical, Spacing.s)
    } else if let copy = item.drive {
      driveRow(copy, original: item.installed)
    } else if let app = item.installed {
      MacAppRow(
        app: app, size: macApps.sizes[app.url], why: moveBlocker(app),
        onMove: { onMove(app) })
    }
  }

  private func moveBlocker(_ app: InstalledApp) -> String? {
    if !drive.isConfigured { return drive.hasNoDrive ? "Set up the drive first." : "Add the keys of the drive in Settings first." }
    if !drive.listLoaded { return "Available once the list of apps on the drive is read." }
    guard let size = macApps.sizes[app.url], let free = drive.summary.map({ $0.freeKB * 1024 }) else { return nil }
    let needed = size + 1_000_000_000
    guard needed > free else { return nil }
    return "Needs \(Bytes.text(needed)) free while it moves. \(Bytes.text(free)) free on this Mac."
  }

  private func driveRow(_ app: DriveApp, original: InstalledApp?) -> some View {
    DriveAppRow(
      app: app, original: original,
      onRemoveOriginal: { if let original { onRemoveOriginal(original, app) } },
      onShowDetails: { detail = app.name },
      activity: drive.activities[app.name], icon: drive.icon(for: app),
      onLaunch: { drive.launch(app) }, onEject: { drive.eject(app) }, onEvict: { drive.evict(app) },
      onUpdate: { drive.update(app) },
      onVerify: { drive.verify(app, installedCopy: original?.url) },
      onKeepWhole: { drive.setKeepsWholeApp($0, for: app) },
      limitsCache: drive.summary.map { $0.kind != "icloud" } ?? false,
      onCacheLimit: { drive.setCacheLimit($0, for: app) },
      onRollback: { drive.rollback(app) },
      onKeepChanges: { drive.keepChanges(app) },
      onChooseLauncher: {
        if let url = chooseApp(message: "Choose the app to open instead of \(app.displayName) (e.g. Riot Client)") {
          drive.setLauncher(url, for: app)
        }
      },
      onClearLauncher: { drive.setLauncher(nil, for: app) })
  }

  @ViewBuilder private func emptyState(_ isEmpty: Bool, total: Int) -> some View {
    if isEmpty {
      if !drive.hasLoaded && total == 0 {
        ProgressView("Reading the drive…")
      } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
        ContentUnavailableView {
          Label("No app matches \"\(query)\"", systemImage: "magnifyingglass")
        } description: {
          Text(filter == .all ? "Check the spelling." : "It may be in another filter.")
        } actions: {
          Button("Clear the search") { query = "" }
          if filter != .all { Button("Search all apps") { filter = .all } }
        }
      } else {
        switch filter {
        case .all:
          ContentUnavailableView {
            Label("No apps found", systemImage: "tray")
          } description: {
            Text("Apps in Drive lists the apps in Applications and in your own Applications folder, and the apps on the drive.")
          } actions: {
            if !drive.isConfigured { Button("Set up the drive…", action: onOpenSettings).buttonStyle(.borderedProminent) }
          }
        case .drive:
          ContentUnavailableView {
            Label("Nothing on the drive yet", systemImage: "externaldrive")
          } description: {
            Text("Move an app to free up its space on this Mac. It stays installed until its copy on the drive is checked.")
          } actions: {
            Button("Show the apps on this Mac") { filter = .mac }
          }
        case .mac:
          ContentUnavailableView(
            "Every app is on the drive", systemImage: "checkmark.circle",
            description: Text("Nothing installed here is left to move. Apps you install in Applications show here."))
        case .progress:
          ContentUnavailableView(
            "Nothing in progress", systemImage: "clock",
            description: Text("Moves, checks and downloads show here while they run."))
        case .attention:
          ContentUnavailableView(
            "Nothing needs attention", systemImage: "checkmark.circle",
            description: Text("Failed checks, locks left by another Mac and changes not on the drive show here."))
        }
      }
    }
  }
}

struct MacAppRow: View {
  let app: InstalledApp
  let size: Int64?
  let why: String?
  let onMove: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      AppIcon(image: NSWorkspace.shared.icon(forFile: app.url.path))
      VStack(alignment: .leading, spacing: Spacing.xs) {
        HStack(spacing: Spacing.s) {
          Text(app.name).font(.headline)
          if let version = app.version { Text(version).foregroundStyle(Palette.inkMuted) }
          StatusBadge(.onMac)
        }
        Text(size.map { "\(Bytes.text($0)) in Applications" } ?? "Calculating size…")
          .font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
        if let why {
          Label {
            Text(why)
          } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.inkMuted)
          }
          .font(.callout).foregroundStyle(Palette.inkMuted)
        }
      }
      Spacer()
      Button(action: onMove) { Label("Move to the drive…", systemImage: "arrow.up.to.line") }
        .buttonStyle(.borderedProminent)
        .disabled(why != nil)
        .help(why ?? "")
      Menu {
        Button("Move to the drive…", action: onMove).disabled(why != nil)
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .accessibilityLabel("More actions for \(app.name)")
    }
    .padding(.vertical, Spacing.s)
  }
}
