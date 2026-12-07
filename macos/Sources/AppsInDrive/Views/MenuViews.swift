import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct CacheLimitChoice {
  let current: Int64?
  let isDisabled: Bool
  let set: (Int64?) -> Void
}

struct AppMenuItems: View {
  let sections: [[AppMenuItem]]
  var showsShortcuts = false
  var cacheLimit: CacheLimitChoice?
  let perform: (AppAction) -> Void

  var body: some View {
    ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
      if index > 0 { Divider() }
      ForEach(section, id: \.action) { item in
        if let isOn = item.isOn {
          Toggle(item.title, isOn: Binding(get: { isOn }, set: { _ in perform(item.action) }))
            .disabled(!item.isEnabled)
          if let cacheLimit { picker(cacheLimit) }
        } else {
          Button(item.title) { perform(item.action) }
            .disabled(!item.isEnabled)
            .keyboardShortcut(showsShortcuts ? Self.shortcut(item.action) : nil)
        }
      }
    }
  }

  private func picker(_ choice: CacheLimitChoice) -> some View {
    Picker("Cache Limit", selection: Binding(get: { choice.current }, set: choice.set)) {
      Text("No Limit").tag(Int64?.none)
      ForEach(CacheLimit.choicesKB(current: choice.current), id: \.self) { kb in
        Text(Bytes.text(kb: kb)).tag(Int64?.some(kb))
      }
    }
    .pickerStyle(.menu)
    .disabled(choice.isDisabled)
  }

  static func shortcut(_ action: AppAction) -> KeyboardShortcut? {
    switch action {
    case .launch: KeyboardShortcut("o")
    case .showInfo: KeyboardShortcut("i")
    case .eject: KeyboardShortcut("e")
    case .uninstall: KeyboardShortcut(.delete)
    default: nil
    }
  }
}

struct AppsInDriveCommands: Commands {
  let drive: DriveStore
  let macApps: MacAppsStore
  let nav: Navigation

  var body: some Commands {
    CommandGroup(replacing: .appSettings) {
      MainWindowButton(String(localized: "Settings…"), shortcut: KeyboardShortcut(",")) { nav.show(.settings) }
    }
    CommandGroup(replacing: .newItem) {
      MoveCommand(actions: AppActions(drive: drive, macApps: macApps, nav: nav))
    }
    CommandGroup(replacing: .textEditing) {
      MainWindowButton(String(localized: "Find…"), shortcut: KeyboardShortcut("f")) { nav.findInLibrary() }
    }
    CommandMenu("App") {
      AppCommandMenu(actions: AppActions(drive: drive, macApps: macApps, nav: nav))
    }
    CommandGroup(before: .sidebar) {
      PaneCommand(title: String(localized: "Library"), pane: .library, shortcut: KeyboardShortcut("1"), nav: nav)
      PaneCommand(title: String(localized: "Storage"), pane: .storage, shortcut: KeyboardShortcut("2"), nav: nav)
      PaneCommand(title: String(localized: "Settings"), pane: .settings, shortcut: KeyboardShortcut("3"), nav: nav)
      Divider()
      Button("Refresh") {
        Task {
          async let driveRead: Void = drive.refresh()
          async let macScan: Void = macApps.reload()
          _ = await (driveRead, macScan)
        }
      }
      .keyboardShortcut("r")
      Divider()
    }
    CommandGroup(before: .windowList) {
      MainWindowButton("Apps in Drive", shortcut: KeyboardShortcut("0")) {}
      MainWindowButton(String(localized: "Activity"), shortcut: KeyboardShortcut("a", modifiers: [.command, .option])) {
        drive.showsActivity = true
      }
      Divider()
    }
    CommandGroup(replacing: .help) {
      HelpCommands(drive: drive)
    }
  }
}

struct MainWindowButton: View {
  let title: String
  let shortcut: KeyboardShortcut
  let action: () -> Void
  @Environment(\.openWindow) private var openWindow

  init(_ title: String, shortcut: KeyboardShortcut, action: @escaping () -> Void) {
    self.title = title
    self.shortcut = shortcut
    self.action = action
  }

  var body: some View {
    Button(title) {
      openWindow(id: "main")
      action()
    }
    .keyboardShortcut(shortcut)
  }
}

struct PaneCommand: View {
  let title: String
  let pane: Pane
  let shortcut: KeyboardShortcut
  let nav: Navigation
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Toggle(
      title,
      isOn: Binding(
        get: { nav.pane == pane },
        set: { _ in
          openWindow(id: "main")
          nav.show(pane)
        })
    )
    .keyboardShortcut(shortcut)
  }
}

struct MoveCommand: View {
  let actions: AppActions
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Button("Move App to Drive…") {
      openWindow(id: "main")
      Task { await actions.moveAnyApp() }
    }
    .keyboardShortcut("m", modifiers: [.command, .shift])
    .disabled(!actions.drive.isConfigured || !actions.drive.listLoaded)
  }
}

struct AppCommandMenu: View {
  let actions: AppActions
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    let item = actions.selected
    AppMenuItems(
      sections: actions.sections(for: item), showsShortcuts: true, cacheLimit: actions.cacheLimit(for: item)
    ) { action in
      guard let item else { return }
      openWindow(id: "main")
      actions.perform(action, on: item)
    }
  }
}

struct HelpCommands: View {
  let drive: DriveStore

  private var logURL: URL { drive.home.appendingPathComponent("rclone.log") }

  var body: some View {
    Link("Apps in Drive Help", destination: URL(string: "https://github.com/grintzdel/apps-in-drive#readme")!)
    Link("Set Up Cloudflare R2", destination: URL(string: "https://developers.cloudflare.com/r2/get-started/")!)
    Divider()
    Button("Show Drive Log") { NSWorkspace.shared.open(logURL) }
      .disabled(!FileManager.default.fileExists(atPath: logURL.path))
    Button("Copy Diagnostics") {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(diagnostics, forType: .string)
    }
    Link("Report a Problem…", destination: URL(string: "https://github.com/grintzdel/apps-in-drive/issues/new")!)
  }

  private var diagnostics: String {
    let info = Bundle.main.infoDictionary ?? [:]
    let version = "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    let log = (try? String(contentsOf: logURL, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    let settings = drive.settings
    let host = URL(string: settings.endpoint)?.host ?? ""
    return Diagnostics.text(
      appVersion: version, system: ProcessInfo.processInfo.operatingSystemVersionString,
      provider: drive.hasNoDrive ? "none" : settings.provider.label, appCount: drive.apps.count, log: log,
      failures: drive.log.finished,
      secrets: [settings.bucket, host, settings.remote, Keychain.storageKeys()?.accessKeyID ?? ""]
        + Diagnostics.secrets(driveLocations: drive.drives.map(\.location)),
      home: FileManager.default.homeDirectoryForCurrentUser.path)
  }
}

extension DriveStore {
  var menuBarMenu: MenuBarMenu {
    let tasks = RunningTask.list(self).filter { !$0.paused && !$0.inBackground }.map { task -> MenuBarTask in
      switch task.activity {
      case .moving(let progress, let appName, _): MenuBarTask.moving(key: task.id, app: appName, progress: progress)
      case .opening(_, let download, let label):
        MenuBarTask.opening(key: task.id, app: task.appName, label: label, download: download)
      case .working(let label, _, let download): MenuBarTask.working(key: task.id, label: label, download: download)
      case .relocating(let progress): MenuBarTask.relocating(key: task.id, progress: progress)
      case .waiting(let title, _): MenuBarTask.working(key: task.id, label: title)
      }
    }
    return MenuBarMenu.make(
      apps: apps, tasks: tasks,
      unseenFailure: log.hasUnseenFailure ? log.finished.first { $0.outcome == .failed } : nil,
      hasNoDrive: hasNoDrive, isUnreachable: hasLoaded && isConfigured && !listLoaded,
      unreachableDrives: Set(unreachable.keys), problemRows: Array(rowProblems.keys),
      needsYou: needsYou.sorted { $0.key < $1.key }.map { MenuBarAlert(title: $0.value, rowID: MenuBarAlert.drivePrefix + $0.key) })
  }
}

struct MenuBarLabel: View {
  let drive: DriveStore
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    let menu = drive.menuBarMenu
    HStack(spacing: 4) {
      switch menu.icon {
      case .idle: Image(nsImage: MenuBarGlyph.image(.idle))
      case .inUse: Image(nsImage: MenuBarGlyph.image(.inUse))
      case .attention: Image(systemName: menu.icon.rawValue)
      }
      if let percent = menu.percent { Text("\(percent)%").monospacedDigit() }
    }
    .accessibilityLabel(menu.icon == .attention ? "Apps in Drive, something needs attention" : "Apps in Drive")
    .onChange(of: drive.windowRequests) { openWindow(id: "main") }
  }
}

struct MenuBarContent: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  let nav: Navigation
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    let menu = drive.menuBarMenu
    switch menu.state {
    case .noDrive:
      Text("No drive set up yet")
      Button("Set Up the Drive…") { open { nav.showsSetup = true } }
    case .unreachable:
      Button {} label: {
        Text("The drive does not answer")
        Text("Apps not on this Mac cannot open")
      }
      .disabled(true)
      Button("Try Again") { Task { await drive.refresh() } }.keyboardShortcut("r")
      Button("Drive Settings…") { open { nav.show(.settings) } }.keyboardShortcut(",")
    case .noApps:
      Text("No app on the drive")
      Button("Move an App to the Drive…") {
        open { Task { await AppActions(drive: drive, macApps: macApps, nav: nav).moveAnyApp() } }
      }
      .keyboardShortcut("m", modifiers: [.command, .shift])
    case .apps:
      EmptyView()
    }
    if !menu.inProgress.isEmpty {
      Section("In Progress") {
        ForEach(menu.inProgress, id: \.key) { task in
          Button {
            open { drive.showsActivity = true }
          } label: {
            Text(task.title)
            if let subtitle = task.subtitle { Text(subtitle) }
          }
        }
      }
    }
    if !menu.attention.isEmpty {
      Section("Needs Attention") {
        ForEach(menu.attention, id: \.self) { alert in
          Button {
            open {
              if let rowID = alert.rowID {
                nav.show(.library)
                nav.selection = rowID
                nav.detail = alert.driveName
              } else {
                drive.showsActivity = true
              }
            }
          } label: {
            Label {
              Text(alert.title)
              Text("Choose to see what to do")
            } icon: {
              Image(systemName: "exclamationmark.triangle.fill")
            }
          }
        }
      }
    }
    if !menu.inUse.isEmpty {
      Section("In Use") {
        ForEach(menu.inUse) { app in
          Button { bringForward(app) } label: { appLabel(app) }
        }
      }
    }
    if !menu.launch.isEmpty {
      Section("Open") {
        ForEach(menu.launch) { launchButton($0, busy: menu.busy[$0.name]) }
        if !menu.allApps.isEmpty {
          Menu("All Apps") {
            ForEach(menu.allApps) { launchButton($0, busy: menu.busy[$0.name]) }
          }
        }
      }
    }
    Divider()
    Button("Open Apps in Drive") { open {} }.keyboardShortcut("0")
    if menu.state == .apps || menu.state == .noApps {
      Button("Drive Settings…") { open { nav.show(.settings) } }.keyboardShortcut(",")
      Button("Refresh") { Task { await drive.refresh() } }.keyboardShortcut("r")
    }
    Divider()
    Button("Quit Apps in Drive") { NSApp.terminate(nil) }.keyboardShortcut("q")
  }

  private func launchButton(_ app: DriveApp, busy: String?) -> some View {
    Button { drive.launch(app) } label: {
      appLabel(app)
      if let busy { Text(busy) } else if app.keepsWholeApp && menuIsLimited { Text("Kept on this Mac") }
    }
    .disabled(busy != nil)
  }

  private var menuIsLimited: Bool { drive.menuBarMenu.state == .unreachable }

  private func appLabel(_ app: DriveApp) -> some View {
    Label {
      Text(app.displayName)
    } icon: {
      if let icon = drive.icon(for: app) { Image(nsImage: Self.small(icon)) }
    }
  }

  private static func small(_ image: NSImage) -> NSImage {
    let copy = image.copy() as? NSImage ?? image
    copy.size = NSSize(width: 16, height: 16)
    return copy
  }

  private func bringForward(_ app: DriveApp) {
    let running = app.bundleID.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
    running?.activate()
  }

  private func open(_ then: () -> Void) {
    openWindow(id: "main")
    NSApp.activate()
    then()
  }
}
