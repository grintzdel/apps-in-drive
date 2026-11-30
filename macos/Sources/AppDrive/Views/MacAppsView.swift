import AppDriveCore
import AppKit
import SwiftUI

struct MacAppsView: View {
  let apps: [InstalledApp]
  let driveApps: [DriveApp]
  let sizes: [URL: Int64]
  let isScanning: Bool
  let movingNames: Set<String>
  let canMove: Bool
  let onMove: (InstalledApp) -> Void
  let onUninstall: (InstalledApp, DriveApp) -> Void
  let onRescan: () -> Void

  private var totalBytes: Int64 { apps.reduce(0) { $0 + (sizes[$1.url] ?? 0) } }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("\(apps.count) apps sur ce Mac · \(Bytes.text(totalBytes))")
          .foregroundStyle(.secondary)
        if isScanning || sizes.count < apps.count { ProgressView().controlSize(.small) }
        Spacer()
        if !canMove { Text("Configure d'abord le drive dans Réglages").foregroundStyle(.orange) }
        Button("Actualiser", action: onRescan)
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
        TableColumn("Taille") { app in
          Text(sizes[app.url].map { Bytes.text($0) } ?? "calcul…").monospacedDigit()
        }
        .width(80)
        TableColumn("Emplacement") { app in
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
    if let copy = InstalledApps.driveCopy(of: app, in: driveApps) {
      HStack(spacing: 8) {
        Badge(text: copy.lastCheck == nil ? "Sur le drive" : "Sur le drive ✓", color: .green)
        Button("Désinstaller") { onUninstall(app, copy) }
          .controlSize(.small)
      }
    } else if movingNames.contains(Slug.make(app.url.lastPathComponent)) {
      HStack(spacing: 6) {
        ProgressView().controlSize(.small)
        Text("Déplacement…").foregroundStyle(.secondary)
      }
    } else {
      Button {
        onMove(app)
      } label: {
        Label("Déplacer vers le drive", systemImage: "icloud.and.arrow.up")
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.small)
      .disabled(!canMove)
    }
  }
}

struct MoveSheet: View {
  let app: InstalledApp
  let sizeBytes: Int64?
  let onCancel: () -> Void
  let onConfirm: (String, URL?) -> Void
  @State private var name = ""
  @State private var launcher: URL?

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SheetHeader(app: app, title: "Déplacer \(app.name) vers le drive",
        subtitle: sizeBytes.map { "\(Bytes.text($0)) à envoyer" } ?? "Taille en cours de calcul")
      Form {
        TextField("Nom sur le drive", text: $name)
        LabeledContent("Ouvrir avec") {
          HStack {
            Text(launcher?.deletingPathExtension().lastPathComponent ?? "l'app elle-même")
            Button("Choisir…") { launcher = chooseApp(message: "App à ouvrir à la place de \(app.name)") }
            if launcher != nil { Button("Retirer") { launcher = nil } }
          }
        }
      }
      .formStyle(.grouped)
      Text("AppDrive copie l'app dans une image, vérifie la copie, l'envoie sur le drive puis contrôle l'image envoyée. L'app reste installée sur le Mac : tu pourras la désinstaller ensuite. Il faut temporairement autant d'espace libre que la taille de l'app.")
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Annuler", role: .cancel, action: onCancel)
        Button("Déplacer") { onConfirm(name, launcher) }
          .buttonStyle(.borderedProminent)
          .disabled(name.isEmpty)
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
      SheetHeader(app: app, title: "Désinstaller \(app.name) du Mac",
        subtitle: sizeBytes.map { "\(Bytes.text($0)) libérés une fois la corbeille vidée" } ?? "Taille en cours de calcul")
      if copy.lastCheck == nil {
        Label("L'image sur le drive n'a pas encore été contrôlée. Vérifie-la avant de désinstaller.",
          systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
      } else {
        Label("Image contrôlée sur le drive.", systemImage: "checkmark.seal")
          .foregroundStyle(.green)
      }
      Form {
        Toggle(isOn: $keepLink) {
          VStack(alignment: .leading) {
            Text("Laisser un lien à \(app.url.deletingLastPathComponent().path)")
            Text("Utile quand un autre logiciel lance cette app (le client Riot pour ses jeux, par exemple).")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      .formStyle(.grouped)
      Text("L'app va à la corbeille et reste lançable depuis AppDrive.")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        if copy.lastCheck == nil { Button("Vérifier l'image", action: onVerify) }
        Spacer()
        Button("Annuler", role: .cancel, action: onCancel)
        Button("Mettre à la corbeille") { onConfirm(keepLink) }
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
