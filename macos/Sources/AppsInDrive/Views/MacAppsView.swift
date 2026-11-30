import AppsInDriveCore
import AppKit
import SwiftUI

struct MacAppsView: View {
  let apps: [InstalledApp]
  let driveApps: [DriveApp]
  let sizes: [URL: Int64]
  let isScanning: Bool
  let movingNames: Set<String>
  let isConfigured: Bool
  let driveListLoaded: Bool
  let onMove: (InstalledApp) -> Void
  let onUninstall: (InstalledApp, DriveApp) -> Void
  let onRescan: () -> Void

  private var totalBytes: Int64 { apps.reduce(0) { $0 + (sizes[$1.url] ?? 0) } }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("\(apps.count) apps on this Mac · \(Bytes.text(totalBytes))")
          .foregroundStyle(.secondary)
        if isScanning || sizes.count < apps.count { ProgressView().controlSize(.small) }
        Spacer()
        if !isConfigured {
          Text("Set up the drive in Settings first").foregroundStyle(.orange)
        } else if !driveListLoaded {
          Text("Reading the drive…").foregroundStyle(.secondary)
        }
        Button("Refresh", action: onRescan)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 10)
      Table(apps) {
        TableColumn("App") { app in
          HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 24, height: 24)
            Text(app.name)
          }
        }
        TableColumn("Version") { app in Text(app.version ?? "—").foregroundStyle(.secondary) }
          .width(80)
        TableColumn("Size") { app in
          Text(sizes[app.url].map { Bytes.text($0) } ?? "calculating…").monospacedDigit()
        }
        .width(80)
        TableColumn("Location") { app in
          Text(app.url.deletingLastPathComponent().path).foregroundStyle(.secondary).lineLimit(1)
        }
        TableColumn("") { app in
          action(for: app)
        }
        .width(210)
      }
    }
  }

  @ViewBuilder private func action(for app: InstalledApp) -> some View {
    switch InstalledApps.moveAvailability(
      of: app, driveApps: driveApps, driveListLoaded: driveListLoaded, isConfigured: isConfigured,
      movingNames: movingNames)
    {
    case .onDrive(let copy):
      HStack(spacing: 8) {
        Badge(text: copy.lastCheck == nil ? "On the drive" : "On the drive ✓", color: .green)
        Button("Uninstall") { onUninstall(app, copy) }
          .controlSize(.small)
      }
    case .moving:
      HStack(spacing: 6) {
        ProgressView().controlSize(.small)
        Text("Moving…").foregroundStyle(.secondary)
      }
    case .available, .driveListLoading, .driveNotConfigured:
      Button {
        onMove(app)
      } label: {
        Label("Move to drive", systemImage: "icloud.and.arrow.up")
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.small)
      .disabled(!isConfigured || !driveListLoaded)
      .help(driveListLoaded ? "Copy the app to the drive" : "Available once the list of apps on the drive is loaded")
    }
  }
}

struct MoveSheet: View {
  let app: InstalledApp
  let sizeBytes: Int64?
  let driveApps: [DriveApp]
  let onCancel: () -> Void
  let onConfirm: (String, URL?) -> Void
  @State private var name = ""
  @State private var launcher: URL?

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SheetHeader(app: app, title: "Move \(app.name) to the drive",
        subtitle: sizeBytes.map { "\(Bytes.text($0)) to upload" } ?? "Calculating size")
      Form {
        TextField("Name on the drive", text: $name)
        if let problem = InstalledApps.nameProblem(name, driveApps: driveApps), !name.isEmpty {
          Text(problem).font(.caption).foregroundStyle(.red)
        }
        LabeledContent("Open with") {
          HStack {
            Text(launcher?.deletingPathExtension().lastPathComponent ?? "the app itself")
            Button("Choose…") { launcher = chooseApp(message: "App to open instead of \(app.name)") }
            if launcher != nil { Button("Remove") { launcher = nil } }
          }
        }
      }
      .formStyle(.grouped)
      Text("Apps in Drive copies the app into an image, checks the copy, uploads it to the drive, then checks the uploaded image. The app stays installed on the Mac: you can uninstall it afterwards. It temporarily needs as much free space as the size of the app.")
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel, action: onCancel)
        Button("Move") { onConfirm(name, launcher) }
          .buttonStyle(.borderedProminent)
          .disabled(InstalledApps.nameProblem(name, driveApps: driveApps) != nil)
      }
    }
    .padding(24)
    .frame(width: 520)
    .onAppear { name = Slug.make(app.url.lastPathComponent) }
  }
}

struct UninstallSheet: View {
  let app: InstalledApp
  let copy: DriveApp
  let sizeBytes: Int64?
  let onCancel: () -> Void
  let onVerify: () -> Void
  let onConfirm: (Bool) -> Void
  @State private var keepLink = true

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SheetHeader(app: app, title: "Uninstall \(app.name) from the Mac",
        subtitle: sizeBytes.map { "\(Bytes.text($0)) freed once the Trash is emptied" } ?? "Calculating size")
      if copy.lastCheck == nil {
        Label("The image on the drive has not been checked yet. Check it before uninstalling.",
          systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
      } else {
        Label("Image checked on the drive.", systemImage: "checkmark.seal")
          .foregroundStyle(.green)
      }
      Form {
        Toggle(isOn: $keepLink) {
          VStack(alignment: .leading) {
            Text("Leave a link at \(app.url.deletingLastPathComponent().path)")
            Text("Useful when other software launches this app (the Riot client for its games, for example).")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      .formStyle(.grouped)
      Text("The app goes to the Trash and can still be launched from Apps in Drive.")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        if copy.lastCheck == nil { Button("Check the image", action: onVerify) }
        Spacer()
        Button("Cancel", role: .cancel, action: onCancel)
        Button("Move to Trash") { onConfirm(keepLink) }
          .buttonStyle(.borderedProminent)
          .tint(.red)
      }
    }
    .padding(24)
    .frame(width: 520)
  }
}

struct SheetHeader: View {
  let app: InstalledApp
  let title: String
  let subtitle: String

  var body: some View {
    HStack(spacing: 12) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
      VStack(alignment: .leading) {
        Text(title).font(.title3.bold())
        Text(subtitle).foregroundStyle(.secondary)
      }
    }
  }
}
