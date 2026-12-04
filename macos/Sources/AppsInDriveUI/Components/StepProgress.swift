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
        Text(model.title).font(.headline).foregroundStyle(Palette.ink)
        if model.stopped { StatusBadge(.stopped) }
      }
      switch style {
      case .compact: Text(model.stepLine).font(.callout).foregroundStyle(Palette.ink)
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
        .accessibilityValue(model.numbers ?? model.stepLine)
      }
      if let numbers = model.numbers {
        Text(numbers).font(.caption).foregroundStyle(Palette.inkMuted).monospacedDigit()
      } else if let detail {
        Text(detail).font(.detailMono).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle)
      }
    }
  }

  private var steps: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      ForEach(model.steps, id: \.step) { row in
        HStack(spacing: Spacing.s) {
          marker(row.state).frame(width: Spacing.l)
          Text(row.step.title)
            .font(.callout.weight(row.state == .current ? .semibold : .regular))
            .foregroundStyle(row.state == .later ? Palette.inkMuted : Palette.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
      }
    }
  }

  @ViewBuilder private func marker(_ state: StepProgressModel.State) -> some View {
    switch state {
    case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.verified)
    case .current: ProgressView().controlSize(.mini).tint(Palette.progress)
    case .later: Image(systemName: "circle.dotted").foregroundStyle(Palette.inkMuted)
    case .stopped: Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
    }
  }
}
