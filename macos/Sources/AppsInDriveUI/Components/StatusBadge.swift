import SwiftUI

public struct StatusBadge: View {
  let status: AppStatus
  let detail: String?
  let showsSymbol: Bool

  public init(_ status: AppStatus, detail: String? = nil, showsSymbol: Bool = true) {
    self.status = status
    self.detail = detail
    self.showsSymbol = showsSymbol
  }

  public var body: some View {
    HStack(spacing: Spacing.xs) {
      if showsSymbol { Image(systemName: status.symbol).accessibilityHidden(true) }
      Text(status.word)
    }
    .font(.captionStrong)
    .foregroundStyle(status.tone.foreground.color)
    .padding(.horizontal, Spacing.s)
    .padding(.vertical, Spacing.xxs)
    .background(status.tone.ground.color, in: Capsule())
    .fixedSize()
    .help(detail ?? "")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(status.word)
    .accessibilityValue(detail ?? "")
  }
}
