import SwiftUI

public struct StorageGauge: View {
  let title: String
  let model: StorageGaugeModel

  public init(title: String, model: StorageGaugeModel) {
    self.title = title
    self.model = model
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(title).font(.caption).foregroundStyle(Palette.inkMuted)
      HStack(spacing: Spacing.s) {
        Text(model.value).font(.headline).foregroundStyle(Palette.ink).monospacedDigit().fixedSize()
        if model.keptDoNotFit {
          StatusBadge(word: String(localized: "Kept apps do not fit"), symbol: "exclamationmark.triangle.fill", tone: .warning)
        }
      }
      ProgressView(value: model.fraction ?? 0)
        .tint(model.keptDoNotFit ? Palette.warning : nil)
        .accessibilityValue(model.value)
      Text(model.note).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}
