import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

struct DriveAppsView: View {
  let apps: [DriveApp]
  let isLoading: Bool
  let activities: [String: Activity]
  let icon: (DriveApp) -> NSImage?
  let onLaunch: (DriveApp) -> Void
  let onEject: (DriveApp) -> Void
  let onEvict: (DriveApp) -> Void
  let onUpdate: (DriveApp) -> Void
  let onVerify: (DriveApp) -> Void
  let onKeepWhole: (DriveApp, Bool) -> Void
  let limitsCache: Bool
  let onCacheLimit: (DriveApp, Int64?) -> Void
  let onRollback: (DriveApp) -> Void
  let onKeepChanges: (DriveApp) -> Void
  let onChooseLauncher: (DriveApp) -> Void
  let onClearLauncher: (DriveApp) -> Void
  let onAddApps: () -> Void

  private var moves: [(String, Activity)] {
    activities.filter { $0.key.hasPrefix("move:") }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
  }

  var body: some View {
    List {
      ForEach(moves, id: \.0) { _, activity in
        if case .moving(let progress, let detail) = activity {
          MoveRow(progress: progress, detail: detail)
        }
      }
      ForEach(apps) { app in
        DriveAppRow(
          app: app, activity: activities[app.name], icon: icon(app),
          onLaunch: { onLaunch(app) }, onEject: { onEject(app) }, onEvict: { onEvict(app) },
          onUpdate: { onUpdate(app) }, onVerify: { onVerify(app) }, onKeepWhole: { onKeepWhole(app, $0) },
          limitsCache: limitsCache, onCacheLimit: { onCacheLimit(app, $0) },
          onRollback: { onRollback(app) },
          onKeepChanges: { onKeepChanges(app) },
          onChooseLauncher: { onChooseLauncher(app) },
          onClearLauncher: { onClearLauncher(app) })
      }
    }
    .overlay {
      if isLoading && apps.isEmpty {
        ProgressView("Reading the drive…")
      } else if apps.isEmpty && moves.isEmpty {
        ContentUnavailableView {
          Label("No app on the drive", systemImage: "externaldrive")
        } description: {
          Text("Move an app from \"On this Mac\" to free up space.")
        } actions: {
          Button("See the apps on this Mac", action: onAddApps)
        }
      }
    }
  }
}

struct DriveAppRow: View {
  let app: DriveApp
  let activity: Activity?
  let icon: NSImage?
  let onLaunch: () -> Void
  let onEject: () -> Void
  let onEvict: () -> Void
  let onUpdate: () -> Void
  let onVerify: () -> Void
  let onKeepWhole: (Bool) -> Void
  let limitsCache: Bool
  let onCacheLimit: (Int64?) -> Void
  let onRollback: () -> Void
  let onKeepChanges: () -> Void
  let onChooseLauncher: () -> Void
  let onClearLauncher: () -> Void
  @State private var confirmingRollback = false
  @State private var confirmingKeepChanges = false

  private var lastLaunch: String {
    guard let seconds = app.lastLaunchSeconds, let kb = app.lastDownloadedKB else { return "" }
    let downloaded = kb > 0 ? "\(Bytes.text(kb: kb)) downloaded" : "nothing downloaded"
    return " · last launch \(LastLaunch.text(seconds: seconds)), \(downloaded)"
  }

  private var openState: Bool? {
    if case .opening(let isOpen, _, _) = activity { return isOpen }
    return nil
  }

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      AppIcon(image: icon)
      VStack(alignment: .leading, spacing: Spacing.xs) {
        HStack {
          Text(app.displayName).font(.headline)
          Text(app.version).foregroundStyle(Palette.inkMuted)
          if app.keepsWholeApp {
            StatusBadge(.keptOnMac, detail: "The whole app stays in the cache on this Mac")
          }
          if let failed = app.failedCheck {
            StatusBadge(.checkFailed, detail: "Checked on \(CheckDate.text(failed))")
          } else if let checked = app.lastCheck {
            StatusBadge(.checked, detail: "Checked on \(CheckDate.text(checked))")
          }
          if openState == nil && app.isMounted { StatusBadge(.inUse) }
        }
        Text("\(Bytes.text(kb: app.driveKB)) on the drive · \(Bytes.text(kb: app.localKB)) on this Mac\(lastLaunch)")
          .font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
        if let launcher = app.launcher {
          Text("Opens with \(URL(fileURLWithPath: launcher).deletingPathExtension().lastPathComponent)")
            .font(.caption).foregroundStyle(Palette.inkMuted)
        }
        if let failed = app.failedCheck {
          Banner(
            .failed,
            message: "The check on \(CheckDate.text(failed)) found \(app.failedCheckFiles ?? 1) file(s) of the \(app.displayName) image missing or different on the drive. Check it again before you rely on it."
          ) {
            Button("Check again", action: onVerify).disabled(activity != nil || app.isMounted)
          }
        } else if LocalChanges.looksLikeAnUpdate(shadowKB: app.shadowKB, isMounted: app.isMounted) {
          Banner(
            .attention,
            message: "\(app.displayName) changed \(Bytes.text(kb: app.shadowKB)) on this Mac, maybe an update. Other Macs do not have these changes until they are on the drive."
          ) {
            Button("Put them on the drive…") { confirmingKeepChanges = true }.disabled(activity != nil)
          }
        }
        if case .working(let label, let detail) = activity { ActivityLine(label: label, detail: detail) }
        if case .opening(false, let download?, let label) = activity { DownloadLine(download: download, label: label) }
      }
      Spacer()
      switch openState {
      case .some(true):
        Button("Open", action: {}).disabled(true)
      case .some(false):
        Button(action: {}) {
          HStack(spacing: Spacing.s) {
            ProgressView().controlSize(.mini)
            Text("Opening…")
          }
        }
        .disabled(true)
      case .none:
        Button(action: onLaunch) { Label("Launch", systemImage: "play.fill") }
          .buttonStyle(.bordered)
          .disabled(activity != nil)
      }
      Menu {
        Button(app.hasFingerprint ? "Check the image on the drive" : "Full check (reads the whole app)…",
          action: onVerify)
          .disabled(app.isMounted)
        Button("Update…", action: onUpdate)
        Button("Put this Mac's changes on the drive…") { confirmingKeepChanges = true }
          .disabled(!LocalChanges.canKeep(shadowKB: app.shadowKB, isMounted: app.isMounted))
        if let kb = app.previousVersionKB {
          Button("Roll back to previous version…") { confirmingRollback = true }
            .disabled(app.isMounted)
            .help("The version before the last update or rollback is kept on the drive (\(Bytes.text(kb: kb)))")
        }
        Button("Eject", action: onEject).disabled(!app.isMounted)
        Button("Free up space on the Mac", action: onEvict).disabled(app.isMounted)
        Toggle("Keep the whole app on this Mac", isOn: Binding(get: { app.keepsWholeApp }, set: onKeepWhole))
        if limitsCache {
          Picker("Cache limit", selection: Binding(get: { app.cacheLimitKB }, set: onCacheLimit)) {
            Text("No limit").tag(Int64?.none)
            ForEach(CacheLimit.choicesKB(current: app.cacheLimitKB), id: \.self) { kb in
              Text(Bytes.text(kb: kb)).tag(Int64?.some(kb))
            }
          }
          .pickerStyle(.menu)
          .disabled(app.keepsWholeApp)
        }
        Divider()
        Button("Choose the app that opens it…", action: onChooseLauncher)
        if app.launcher != nil { Button("Open it directly", action: onClearLauncher) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .accessibilityLabel("More actions for \(app.displayName)")
      .menuStyle(.borderlessButton)
      .fixedSize()
      .disabled(activity != nil)
    }
    .padding(.vertical, Spacing.s)
    .confirmationDialog(
      "Roll \(app.displayName) back to its previous version?", isPresented: $confirmingRollback, titleVisibility: .visible
    ) {
      Button("Roll back", role: .destructive, action: onRollback)
    } message: {
      Text(
        "The image on the drive goes back, on every Mac, to the version it had before the last update or rollback. The version it replaces stays on the drive, so rolling back again returns to it. Changes \(app.displayName) made on this Mac since are dropped."
      )
    }
    .confirmationDialog(
      "Put the changes \(app.displayName) made on this Mac on the drive?", isPresented: $confirmingKeepChanges,
      titleVisibility: .visible
    ) {
      Button("Put them on the drive", action: onKeepChanges)
    } message: {
      Text(
        "Every Mac gets the files \(app.displayName) added, changed or removed here, such as an update its launcher installed. The version on the drive now is kept, so Roll back returns to it."
      )
    }
  }
}

struct MoveRow: View {
  let progress: MoveProgress
  let detail: String?

  var body: some View {
    HStack(spacing: Spacing.m) {
      AppIcon(image: nil)
      VStack(alignment: .leading, spacing: Spacing.xs) {
        HStack {
          Text("Step \(progress.step.number)/\(MoveProgress.Step.allCases.count) · \(progress.step.title)").font(.callout)
          Spacer()
          if let fraction = progress.fraction {
            Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(Palette.inkMuted)
          }
        }
        if let fraction = progress.fraction {
          ProgressView(value: fraction)
        } else {
          ProgressView().progressViewStyle(.linear)
        }
        if let transfer = progress.transfer {
          Text("\(Bytes.text(kb: transfer.doneBytes / 1024)) of \(Bytes.text(kb: transfer.totalBytes / 1024)) · \(TimeLeft.text(seconds: transfer.secondsLeft))")
            .font(.caption).foregroundStyle(Palette.inkMuted).monospacedDigit()
        } else if let detail {
          Text(detail).font(.detailMono).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle)
        }
      }
    }
    .padding(.vertical, Spacing.s)
  }
}

struct ActivityLine: View {
  let label: String
  let detail: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(label).font(.callout)
      ProgressView().progressViewStyle(.linear)
      if let detail {
        Text(detail).font(.detailMono).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle)
      }
    }
  }
}

struct DownloadLine: View {
  let download: DownloadProgress
  let label: String?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(label ?? "Downloading what the app reads before it opens").font(.callout)
      ProgressView(value: download.fraction ?? 0).progressViewStyle(.linear)
      Text("\(Bytes.text(kb: download.doneBytes / 1024)) of \(Bytes.text(kb: download.totalBytes / 1024)) · \(TimeLeft.text(seconds: download.secondsLeft))")
        .font(.caption).foregroundStyle(Palette.inkMuted).monospacedDigit()
    }
  }
}

struct AppIcon: View {
  let image: NSImage?

  var body: some View {
    Group {
      if let image {
        Image(nsImage: image).resizable()
      } else {
        Image(systemName: "app.dashed").resizable().foregroundStyle(.tertiary)
      }
    }
    .frame(width: Size.iconAppRow, height: Size.iconAppRow)
  }
}

