import AppsInDriveCore
import SwiftUI

public struct StepProgress: View {
  public enum Style: Sendable { case compact, expanded }

  let model: StepProgressModel
  let style: Style
  let detail: String?

  public init(_ model: StepProgressModel, style: Style = .compact, detail: String? = nil) {
    self.model = model
    self.style = style
    self.detail = detail
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(spacing: Spacing.s) {
        Text(model.title).font(.headline).foregroundStyle(RowInk(.ink))
        if model.stopped { StatusBadge(.stopped) }
      }
      switch style {
      case .compact: Text(model.stepLine).font(.callout).foregroundStyle(RowInk(.ink))
      case .expanded: steps
      }
      if !model.stopped {
        Group {
          if let fraction = model.fraction {
            ProgressView(value: fraction)
          } else {
            ProgressView().progressViewStyle(.linear)
          }
        }
        .accessibilityLabel(model.title)
        .accessibilityValue(model.spokenValue)
      }
      if let numbers = model.numbers {
        Text(numbers).font(.callout).foregroundStyle(RowInk(.inkMuted)).monospacedDigit()
      } else if let detail {
        Text(detail).font(.detailMono).foregroundStyle(RowInk(.inkMuted)).lineLimit(1).truncationMode(.middle)
      }
    }
    .onChange(of: model) { previous, model in
      if let text = model.announcement(after: previous) { AccessibilityNotification.Announcement(text).post() }
    }
  }

  private var steps: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      ForEach(model.steps, id: \.number) { row in
        HStack(spacing: Spacing.s) {
          marker(row.state).frame(width: Spacing.l)
          Text(row.title)
            .font(.callout.weight(row.state == .current ? .semibold : .regular))
            .foregroundStyle(RowInk(row.state == .later ? .inkMuted : .ink))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
      }
    }
  }

  @ViewBuilder private func marker(_ state: StepProgressModel.State) -> some View {
    switch state {
    case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(RowInk(.verified))
    case .current: ProgressView().controlSize(.mini).tint(Palette.progress)
    case .later: Image(systemName: "circle.dotted").foregroundStyle(RowInk(.inkMuted))
    case .stopped: Image(systemName: "xmark.octagon.fill").foregroundStyle(RowInk(.error))
    }
  }
}
