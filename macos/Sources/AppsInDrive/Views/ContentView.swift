import AppsInDriveCore
import AppKit
import SwiftUI

enum Pane: Hashable {
  case drive, mac, settings
}

struct ContentView: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  @State private var pane: Pane? = .drive
  @State private var moving: InstalledApp?
  @State private var uninstalling: Uninstall?

  var body: some View {
    NavigationSplitView {
      List(selection: $pane) {
        Label("On the drive", systemImage: "externaldrive.badge.icloud").tag(Pane.drive)
        Label("On this Mac", systemImage: "laptopcomputer").tag(Pane.mac)
        Label("Drive settings", systemImage: "gearshape").tag(Pane.settings)
      }
      .navigationSplitViewColumnWidth(210)
    } detail: {
      VStack(spacing: 0) {
        SummaryBar(
          providerLabel: drive.settings.provider.label,
          summary: drive.summary,
          driveKB: drive.driveKB,
          appCount: drive.apps.count)
        Divider()
        if let notice = drive.notice {
          NoticeBar(text: notice) { drive.notice = nil }
        }
        detail
      }
    }
    .task {
      if !drive.isConfigured { pane = .settings }
      async let driveRead: Void = drive.refresh()
      async let macScan: Void = macApps.reload()
      _ = await (driveRead, macScan)
    }
    .sheet(item: $moving) { app in
      MoveSheet(
        app: app,
        sizeBytes: macApps.sizes[app.url],
        driveApps: drive.apps,
        onCancel: { moving = nil },
        onConfirm: { name, launcher in
          drive.move(app, sizeBytes: macApps.sizes[app.url] ?? 0, name: name, launcher: launcher)
          moving = nil
          pane = .drive
        })
    }
    .sheet(item: $uninstalling) { item in
      UninstallSheet(
        app: item.app,
        copy: item.copy,
        sizeBytes: macApps.sizes[item.app.url],
        onCancel: { uninstalling = nil },
        onVerify: {
          drive.verify(item.copy, installedCopy: item.app.url)
          uninstalling = nil
          pane = .drive
        },
        onConfirm: { keepLink in
          uninstalling = nil
          Task {
            if await drive.uninstall(item.app, copy: item.copy, sizeBytes: macApps.sizes[item.app.url], keepLink: keepLink) {
              macApps.forget(item.app)
              await drive.refresh()
            }
          }
        })
    }
    .alert(
      "Apps in Drive",
      isPresented: Binding(get: { drive.error != nil }, set: { if !$0 { drive.error = nil } }),
      actions: { Button("OK") { drive.error = nil } },
      message: { Text(drive.error ?? "") })
  }

  @ViewBuilder private var detail: some View {
    switch pane ?? .drive {
    case .drive:
      DriveAppsView(
        apps: drive.apps,
        isLoading: !drive.hasLoaded,
        activities: drive.activities,
        icon: drive.icon(for:),
        onLaunch: drive.launch,
        onEject: drive.eject,
        onEvict: drive.evict,
        onUpdate: drive.update,
        onVerify: { app in
          drive.verify(app, installedCopy: macApps.apps.first { $0.bundleID != nil && $0.bundleID == app.bundleID }?.url)
        },
        onKeepWhole: { drive.setKeepsWholeApp($1, for: $0) },
        limitsCache: drive.summary.map { $0.kind != "icloud" } ?? false,
        onCacheLimit: { drive.setCacheLimit($1, for: $0) },
        onRollback: drive.rollback,
        onKeepChanges: drive.keepChanges,
        onChooseLauncher: { app in
          if let url = chooseApp(message: "Choose the app to open instead of \(app.displayName) (e.g. Riot Client)") {
            drive.setLauncher(url, for: app)
          }
        },
        onClearLauncher: { drive.setLauncher(nil, for: $0) },
        onAddApps: { pane = .mac })
    case .mac:
      MacAppsView(
        apps: macApps.sortedApps,
        driveApps: drive.apps,
        sizes: macApps.sizes,
        isScanning: macApps.isScanning,
        movingNames: Set(drive.activities.keys.filter { $0.hasPrefix("move:") }.map { String($0.dropFirst(5)) }),
        isConfigured: drive.isConfigured,
        driveListLoaded: drive.listLoaded,
        onMove: { moving = $0 },
        onUninstall: { uninstalling = Uninstall(app: $0, copy: $1) },
        onRescan: { Task { await macApps.reload() } })
    case .settings:
      SettingsView(
        settings: drive.settings,
        hasKeys: drive.hasKeys,
        onSave: drive.save,
        onCheck: drive.checkConnection,
        onImport: drive.importFromRclone,
        onDeleteRemote: drive.deleteRcloneRemote)
    }
  }
}

struct Uninstall: Identifiable {
  var id: URL { app.url }
  let app: InstalledApp
  let copy: DriveApp
}

@MainActor func chooseApp(message: String) -> URL? {
  let panel = NSOpenPanel()
  panel.message = message
  panel.directoryURL = URL(fileURLWithPath: "/Applications")
  panel.allowedContentTypes = [.application]
  panel.canChooseDirectories = false
  return panel.runModal() == .OK ? panel.url : nil
}

struct NoticeBar: View {
  let text: String
  let onClose: () -> Void

  var body: some View {
    HStack {
      Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      Text(text)
      Spacer()
      Button("Close", action: onClose).buttonStyle(.borderless)
    }
    .padding(10)
    .background(.green.opacity(0.08))
  }
}
