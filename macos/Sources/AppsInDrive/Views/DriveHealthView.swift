import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct DriveHealthSection: View {
  let drive: DriveStore
  @State private var selected: String?

  private var rows: [DriveHealthRow] { drive.healthRows }

  var body: some View {
    Section {
      Grid(alignment: .leading, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.s) {
        GridRow {
          ForEach([String(localized: "Drive"), String(localized: "Reachable"), String(localized: "Read and write"), String(localized: "Space used"), String(localized: "On this Mac"), String(localized: "Per month")], id: \.self) {
            Text($0).font(.caption).foregroundStyle(Palette.inkMuted)
          }
        }
        .accessibilityHidden(true)
        Divider()
        ForEach(rows) { row in
          GridRow {
            Label(row.name, systemImage: row.symbol).fontWeight(selected == row.id ? .semibold : .regular)
              .accessibilityElement(children: .ignore)
              .accessibilityLabel(
                String(
                  localized:
                    "\(row.name): \(row.reachable), \(row.readWrite), \(Bytes.text(kb: row.usedKB)) used, \(Bytes.text(kb: row.localKB)) on this Mac, \(cost(row).text)"
                ))
              .accessibilityAddTraits(selected == row.id ? [.isButton, .isSelected] : .isButton)
              .accessibilityAction { selected = row.id }
            Group {
              Label(row.reachable, systemImage: symbol(row.tone)).foregroundStyle(color(row.tone))
              Text(row.readWrite)
              Text(Bytes.text(kb: row.usedKB)).monospacedDigit()
              Text(Bytes.text(kb: row.localKB)).monospacedDigit()
              Text(cost(row).text).monospacedDigit()
            }
            .accessibilityHidden(true)
          }
          .font(.callout)
          .contentShape(Rectangle())
          .onTapGesture { selected = row.id }
        }
      }
      if let row = rows.first(where: { $0.id == selected }) ?? rows.first, let info = drive.drives.first(where: { $0.id == row.id }) {
        let estimate = cost(row)
        LabeledContent("Estimated cost for \(row.name)") {
          VStack(alignment: .trailing, spacing: 2) {
            Text(estimate.text).monospacedDigit()
            if let formula = estimate.formula {
              Text(formula).font(.caption).foregroundStyle(Palette.inkMuted).monospacedDigit()
            }
          }
        }
        LabeledContent("What it covers") {
          Text(DriveHealth.costNote(of: info)).font(.callout).foregroundStyle(Palette.inkMuted)
            .multilineTextAlignment(.trailing)
        }
        LabeledContent("Leftovers", value: DriveHealth.leftoversText(drive.healthReports[row.id]))
        if let report = drive.healthReports[row.id], !report.passed, !report.detail.isEmpty {
          LabeledContent("Last error") {
            Text(report.detail).font(.detailMono).foregroundStyle(Palette.inkMuted).textSelection(.enabled)
          }
        }
      }
    } header: {
      HStack {
        Text("Drive health")
        Spacer()
        Text(checkedText).font(.callout).foregroundStyle(Palette.inkMuted)
        Button {
          Task { await drive.checkAllDrives() }
        } label: {
          if drive.checkingHealth {
            HStack(spacing: Spacing.xs) {
              ProgressView().controlSize(.small)
              Text("Checking…")
            }
          } else {
            Label("Check all drives", systemImage: "arrow.clockwise")
          }
        }
        .disabled(drive.checkingHealth)
      }
    } footer: {
      Text("A check writes a small test file on each drive, reads it back and deletes it. Space used is the sum of the apps' images.")
        .font(.caption).foregroundStyle(Palette.inkMuted)
    }
    .task { if drive.healthCheckedAt == nil { await drive.checkAllDrives() } }
  }

  private var checkedText: String {
    guard let at = drive.healthCheckedAt else { return drive.checkingHealth ? "" : String(localized: "Not checked yet") }
    return String(localized: "Checked \(at.formatted(.relative(presentation: .named)))")
  }

  private func cost(_ row: DriveHealthRow) -> DriveCost {
    guard let info = drive.drives.first(where: { $0.id == row.id }) else { return DriveCost(text: "—", formula: nil) }
    return DriveHealth.cost(of: info, kb: row.usedKB)
  }

  private func symbol(_ tone: DriveHealthRow.Tone) -> String {
    switch tone {
    case .ok: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    case .error: "xmark.octagon.fill"
    case .unknown: "circle.dotted"
    }
  }

  private func color(_ tone: DriveHealthRow.Tone) -> Color {
    switch tone {
    case .ok: Palette.verified
    case .warning: Palette.warning
    case .error: Palette.error
    case .unknown: Palette.inkMuted
    }
  }
}
