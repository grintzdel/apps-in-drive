import AppDriveCore
import AppKit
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
          onUpdate: { onUpdate(app) }, onVerify: { onVerify(app) }, onChooseLauncher: { onChooseLauncher(app) },
          onClearLauncher: { onClearLauncher(app) })
      }
    }
    .overlay {
      if isLoading && apps.isEmpty {
        ProgressView("Lecture du drive…")
      } else if apps.isEmpty && moves.isEmpty {
        ContentUnavailableView {
          Label("Aucune app sur le drive", systemImage: "externaldrive")
        } description: {
          Text("Déplace une app depuis « Sur ce Mac » pour libérer de la place.")
        } actions: {
          Button("Voir les apps du Mac", action: onAddApps)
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
  let onChooseLauncher: () -> Void
  let onClearLauncher: () -> Void

  private var openState: Bool? {
    if case .opening(let isOpen) = activity { return isOpen }
    return nil
  }

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      AppIcon(image: icon)
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(app.displayName).font(.headline)
          Text(app.version).foregroundStyle(.secondary)
          if openState == nil && app.isMounted { Badge(text: "Monté", color: .blue) }
          if let checked = app.lastCheck {
            Badge(text: "Contrôlée", color: .green).help("Image contrôlée sur le drive le \(checked.replacingOccurrences(of: "T", with: " à "))")
          }
        }
        Text("\(Bytes.text(kb: app.driveKB)) sur le drive · \(Bytes.text(kb: app.localKB)) sur le Mac")
          .font(.callout).foregroundStyle(.secondary)
        if let launcher = app.launcher {
          Text("S'ouvre avec \(URL(fileURLWithPath: launcher).deletingPathExtension().lastPathComponent)")
            .font(.caption).foregroundStyle(.secondary)
        }
        if app.shadowKB > 1_048_576 {
          Label(
            "\(Bytes.text(kb: app.shadowKB)) d'écritures locales (mises à jour faites hors session de mise à jour). Lance « Mettre à jour » pour les envoyer sur le drive.",
            systemImage: "exclamationmark.triangle"
          )
          .font(.caption).foregroundStyle(.orange)
        }
        if case .working(let label, let detail) = activity { ActivityLine(label: label, detail: detail) }
      }
      Spacer()
      switch openState {
      case .some(true):
        Button("Ouvert", action: {}).disabled(true)
      case .some(false):
        Button(action: {}) {
          HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text("Ouverture…")
          }
        }
        .disabled(true)
      case .none:
        Button("Lancer", action: onLaunch)
          .buttonStyle(.borderedProminent)
          .disabled(activity != nil)
      }
      Menu {
        Button(app.hasFingerprint ? "Vérifier l'image sur le drive" : "Vérification complète (lit toute l'app)…",
          action: onVerify)
          .disabled(app.isMounted)
        Button("Mettre à jour…", action: onUpdate)
        Button("Éjecter", action: onEject).disabled(!app.isMounted)
        Button("Libérer l'espace sur le Mac", action: onEvict).disabled(app.isMounted)
        Divider()
        Button("Choisir l'app qui l'ouvre…", action: onChooseLauncher)
        if app.launcher != nil { Button("L'ouvrir directement", action: onClearLauncher) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .disabled(activity != nil)
    }
    .padding(.vertical, 6)
  }
}

struct MoveRow: View {
  let progress: MoveProgress
  let detail: String?

  var body: some View {
    HStack(spacing: 14) {
      AppIcon(image: nil)
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text("Étape \(progress.step.number)/\(MoveProgress.Step.allCases.count) · \(progress.step.title)").font(.callout)
          Spacer()
          if let fraction = progress.fraction {
            Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
          }
        }
        if let fraction = progress.fraction {
          ProgressView(value: fraction)
        } else {
          ProgressView().progressViewStyle(.linear)
        }
        if let detail {
          Text(detail).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
      }
    }
    .padding(.vertical, 6)
  }
}

struct ActivityLine: View {
  let label: String
  let detail: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.callout)
      ProgressView().progressViewStyle(.linear)
      if let detail {
        Text(detail).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
      }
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
    .frame(width: 40, height: 40)
  }
}

struct Badge: View {
  let text: String
  let color: Color

  var body: some View {
    Text(text)
      .font(.caption.bold())
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(color.opacity(0.15), in: Capsule())
      .foregroundStyle(color)
      .fixedSize()
  }
}
